/*
 *  SPDX-License-Identifier: Apache-2.0 WITH SHL-2.1
 */
/*
 *  Description   : Behavioral model of a 1RW SRAM with write atom enable and ECC.
 *
 *                  User rows merge masked writes locally. Data SRAM callers
 *                  supply the complete payload for each enabled word.
 */
module hpdcache_sram_watomenable_ecc_1rw
#(
    parameter int unsigned ADDR_SIZE = 0,
    parameter int unsigned DATA_SIZE = 0,
    parameter int unsigned DEPTH = 2**ADDR_SIZE,
    parameter int unsigned ATOM_SIZE = DATA_SIZE >= 8 ? 8 : DATA_SIZE,
    parameter int unsigned NDATA = 1,
    parameter bit MERGE_WRITES = 1'b1,
    localparam int unsigned NATOMS = (DATA_SIZE + ATOM_SIZE - 1)/ATOM_SIZE
)
(
    input  logic                           clk,
    input  logic                           rst_n,
    input  logic                           cs,
    input  logic                           we,
    input  logic [ADDR_SIZE-1:0]           addr,
    input  logic [NDATA-1:0][DATA_SIZE-1:0] wdata,
    input  logic [NDATA-1:0][NATOMS-1:0]     watomenable,
    output logic [NDATA-1:0][DATA_SIZE-1:0] rdata,

    input  logic                           err_inj_i,
    input  logic [NDATA-1:0][DATA_SIZE-1:0] err_inj_msk_i,
    output logic [NDATA-1:0][NATOMS-1:0]     err_cor_o,
    output logic [NDATA-1:0][NATOMS-1:0]     err_unc_o
);

    import prim_secded_pkg::*;

    localparam bit NATIVE_WIDTH = is_width_valid(SecdedHsiao, DATA_SIZE);
    localparam bit WIDE_HSIAO = !MERGE_WRITES && (DATA_SIZE % 64 == 0);
    localparam bit HAMMING = !NATIVE_WIDTH && !WIDE_HSIAO;
    localparam int unsigned CHUNK_SIZE = WIDE_HSIAO ? 64 : DATA_SIZE;
    localparam int unsigned NCHUNKS = DATA_SIZE / CHUNK_SIZE;

    localparam int unsigned HAM_K = CHUNK_SIZE;
`include "hpdcache_secded_hamming.svh"

    localparam int unsigned CHECK_BITS = HAMMING ? HAM_R + 1 :
                                        get_synd_width(SecdedHsiao, CHUNK_SIZE);
    localparam int unsigned CW_SIZE = CHUNK_SIZE + CHECK_BITS;
    localparam int unsigned ENCODED_SIZE = NCHUNKS * CW_SIZE;
    localparam int unsigned SRAM_SIZE = (MERGE_WRITES || HAMMING) ? ENCODED_SIZE :
                                        ((ENCODED_SIZE + 7) / 8) * 8;
    localparam int unsigned SRAM_ATOM = HAMMING ? SRAM_SIZE : 8;

    typedef logic [CW_SIZE-1:0] codeword_t;
    typedef logic [CHUNK_SIZE-1:0] chunk_t;
    typedef struct packed {
        chunk_t data;
        logic cor;
        logic unc;
    } decoded_t;

    function automatic codeword_t ecc_encode(chunk_t data);
        case (CHUNK_SIZE)
            29: return codeword_t'(prim_secded_36_29_enc(29'(data)));
            32: return codeword_t'(prim_secded_39_32_enc(32'(data)));
            48: return codeword_t'(prim_secded_55_48_enc(48'(data)));
            64: return codeword_t'(prim_secded_72_64_enc(64'(data)));
            default: return codeword_t'(ham_encode(data));
        endcase
    endfunction

    function automatic decoded_t ecc_decode(codeword_t code);
        decoded_t decoded;
        case (CHUNK_SIZE)
            29: begin
                secded_36_29_t result;
                result = prim_secded_36_29_dec(36'(code));
                decoded = '{chunk_t'(result.data), result.err[0], result.err[1]};
            end
            32: begin
                secded_39_32_t result;
                result = prim_secded_39_32_dec(39'(code));
                decoded = '{chunk_t'(result.data), result.err[0], result.err[1]};
            end
            48: begin
                secded_55_48_t result;
                result = prim_secded_55_48_dec(55'(code));
                decoded = '{chunk_t'(result.data), result.err[0], result.err[1]};
            end
            64: begin
                secded_72_64_t result;
                result = prim_secded_72_64_dec(72'(code));
                decoded = '{chunk_t'(result.data), result.err[0], result.err[1]};
            end
            default: begin
                ham_cw_t corrected;
                corrected = ham_correct(ham_cw_t'(code), decoded.cor, decoded.unc);
                decoded.data = ham_extract(corrected);
            end
        endcase
        return decoded;
    endfunction

    logic [NDATA-1:0][SRAM_SIZE-1:0] stored, encoded, write_old;
    logic [NDATA-1:0] word_enable;
    logic [NDATA-1:0][DATA_SIZE-1:0] write_data;
    logic [NDATA-1:0] poison;

    for (genvar word_idx = 0; word_idx < NDATA; word_idx++) begin : gen_word
        logic [NCHUNKS-1:0] corrected, uncorrectable;
        codeword_t [NCHUNKS-1:0] write_code;

        assign word_enable[word_idx] = |watomenable[word_idx];
        assign err_unc_o[word_idx] = {NATOMS{|uncorrectable}};
        assign err_cor_o[word_idx] = {NATOMS{(|corrected) && !(|uncorrectable)}};

        if (MERGE_WRITES) begin : gen_merge
            decoded_t old_word;
            assign old_word = ecc_decode(codeword_t'(write_old[word_idx]));
            for (genvar bit_idx = 0; bit_idx < DATA_SIZE; bit_idx++) begin : gen_bit
                assign write_data[word_idx][bit_idx] = watomenable[word_idx][bit_idx / ATOM_SIZE] ?
                    wdata[word_idx][bit_idx] : old_word.data[bit_idx];
            end
            // Retain the uncorrectable indication until a complete overwrite.
            assign poison[word_idx] = !(&watomenable[word_idx]) && old_word.unc;
        end else begin : gen_full_word
            assign write_data[word_idx] = wdata[word_idx];
            assign poison[word_idx] = 1'b0;
        end

        for (genvar k = 0; k < NCHUNKS; k++) begin : gen_chunk
            codeword_t read_code;
            decoded_t decoded;
            assign write_code[k] = ecc_encode(write_data[word_idx][k*CHUNK_SIZE +: CHUNK_SIZE]) ^
                                   (poison[word_idx] ? codeword_t'(3) : codeword_t'(0));

            // Keep the existing physical layout: packed data followed by check
            // bits for Hsiao, and the native interleaved codeword for Hamming.
            if (HAMMING) begin : gen_hamming_layout
                assign read_code = CW_SIZE'(stored[word_idx]);
                assign encoded[word_idx] = SRAM_SIZE'(write_code[k]);
            end else begin : gen_hsiao_layout
                assign read_code = {
                    stored[word_idx][DATA_SIZE + k*CHECK_BITS +: CHECK_BITS],
                    stored[word_idx][k*CHUNK_SIZE +: CHUNK_SIZE]
                };
                assign encoded[word_idx][k*CHUNK_SIZE +: CHUNK_SIZE] =
                    write_code[k][CHUNK_SIZE-1:0];
                assign encoded[word_idx][DATA_SIZE + k*CHECK_BITS +: CHECK_BITS] =
                    write_code[k][CHUNK_SIZE +: CHECK_BITS];
            end

            assign decoded = ecc_decode(read_code);
            assign corrected[k] = decoded.cor;
            assign uncorrectable[k] = decoded.unc;
            assign rdata[word_idx][k*CHUNK_SIZE +: CHUNK_SIZE] =
                (MERGE_WRITES && decoded.unc) ? '0 : decoded.data;
        end

        if (SRAM_SIZE > ENCODED_SIZE) begin : gen_padding
            assign encoded[word_idx][ENCODED_SIZE +: SRAM_SIZE-ENCODED_SIZE] = '0;
        end
    end

    logic unused_err_inj;
    assign unused_err_inj = 1'b0 && (err_inj_i & |err_inj_msk_i);

`ifdef HPDCACHE_FAULT_INJ
    localparam int unsigned FI_ENTRY_BITS = NDATA * SRAM_SIZE;
    localparam int unsigned FI_NCW = NDATA * NCHUNKS;
    localparam int unsigned FI_CW_BITS = CW_SIZE;

    function automatic int unsigned fi_bit_pos(int unsigned cw, int unsigned c);
        int unsigned offset, chunk_idx;
        offset = (cw / NCHUNKS) * SRAM_SIZE;
        chunk_idx = cw % NCHUNKS;
        if (HAMMING) return offset + c;
        if (c < CHUNK_SIZE) return offset + chunk_idx*CHUNK_SIZE + c;
        return offset + DATA_SIZE + chunk_idx*CHECK_BITS + c - CHUNK_SIZE;
    endfunction
`endif

    if (MERGE_WRITES) begin : gen_atom_ram
        hpdcache_sram_watomenable_1rw #(
            .ADDR_SIZE    (ADDR_SIZE),
            .DATA_SIZE    (NDATA*SRAM_SIZE),
            .DEPTH        (DEPTH),
            .ATOM_SIZE    (SRAM_SIZE),
            .WRITE_LOOKUP (1'b1)
        ) i_sram (
            .clk, .rst_n, .cs, .we, .addr,
            .wdata (encoded), .watomenable (word_enable), .rdata (stored),
            .write_old_o (write_old)
        );
`ifdef HPDCACHE_FAULT_INJ
`include "hpdcache_sram_fault_inj.svh"
`endif
    end else begin : gen_byte_ram
        logic [NDATA-1:0][SRAM_SIZE/SRAM_ATOM-1:0] write_mask;
        assign write_old = '0;
        for (genvar i = 0; i < NDATA; i++) begin : gen_mask
            assign write_mask[i] = {(SRAM_SIZE/SRAM_ATOM){word_enable[i]}};
        end

        hpdcache_sram_wbyteenable_1rw #(
            .ADDR_SIZE (ADDR_SIZE),
            .DATA_SIZE (SRAM_SIZE),
            .DEPTH     (DEPTH),
            .ATOM_SIZE (SRAM_ATOM),
            .NDATA     (NDATA)
        ) i_sram (
            .clk, .rst_n, .cs, .we, .addr,
            .wdata (encoded), .wbyteenable (write_mask), .rdata (stored)
        );
`ifdef HPDCACHE_FAULT_INJ
`include "hpdcache_sram_fault_inj.svh"
`endif
    end

endmodule : hpdcache_sram_watomenable_ecc_1rw
