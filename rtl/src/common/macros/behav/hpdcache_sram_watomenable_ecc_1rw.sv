/*
 *  SPDX-License-Identifier: Apache-2.0 WITH SHL-2.1
 */
/*
 *  Description   : Behavioral model of a 1RW SRAM with write atom enable and ECC.
 *
 *                  One extended Hamming SECDED code protects the whole row.
 *                  Masked writes decode and merge the old row before encoding.
 */
module hpdcache_sram_watomenable_ecc_1rw
#(
    parameter int unsigned ADDR_SIZE = 0,
    parameter int unsigned DATA_SIZE = 0,
    parameter int unsigned DEPTH = 2**ADDR_SIZE,
    parameter int unsigned ATOM_SIZE = DATA_SIZE >= 8 ? 8 : DATA_SIZE,
    localparam int unsigned NATOMS = (DATA_SIZE + ATOM_SIZE - 1)/ATOM_SIZE
)
(
    input  logic                         clk,
    input  logic                         rst_n,
    input  logic                         cs,
    input  logic                         we,
    input  logic [ADDR_SIZE-1:0]         addr,
    input  logic [DATA_SIZE-1:0]         wdata,
    input  logic [NATOMS-1:0]            watomenable,
    output logic [DATA_SIZE-1:0]         rdata,

    input  logic                         err_inj_i,
    input  logic [DATA_SIZE-1:0]         err_inj_msk_i,
    output logic [NATOMS-1:0]            err_cor_o,
    output logic [NATOMS-1:0]            err_unc_o
);

    localparam int unsigned HAM_K = DATA_SIZE;
`include "hpdcache_secded_hamming.svh"

    ham_cw_t write_old, write_corrected, write_encoded;
    ham_cw_t read_raw, read_corrected;
    ham_data_t merged;
    logic unused_write_cor, write_unc, read_cor, read_unc;

    hpdcache_sram_watomenable_1rw #(
        .ADDR_SIZE    (ADDR_SIZE),
        .DATA_SIZE    (HAM_CW_SIZE),
        .DEPTH        (DEPTH),
        .ATOM_SIZE    (HAM_CW_SIZE),
        .WRITE_LOOKUP (1'b1)
    ) i_sram (
        .clk,
        .rst_n,
        .cs,
        .we,
        .addr,
        .wdata       (write_encoded),
        .watomenable (|watomenable),
        .rdata       (read_raw),
        .write_old_o (write_old)
    );

    always_comb begin
        write_corrected = ham_correct(write_old, unused_write_cor, write_unc);
        merged = ham_extract(write_corrected);
        for (int i = 0; i < DATA_SIZE; i++) begin
            if (watomenable[i / ATOM_SIZE]) merged[i] = wdata[i];
        end
        write_encoded = ham_encode(merged);
        // Preserve the uncorrectable indication across masked writes. Only
        // a full overwrite (e.g. a new refill) may replace the poisoned row.
        if (!(&watomenable) && write_unc) write_encoded ^= ham_cw_t'(3);

        read_corrected = ham_correct(read_raw, read_cor, read_unc);
        rdata = read_unc ? '0 : ham_extract(read_corrected);
    end

    // A row-level error provides no reliable per-atom fault location.
    assign err_cor_o = {NATOMS{read_cor}};
    assign err_unc_o = {NATOMS{read_unc}};

    //  The error injection interface is not used by this model (faults are injected by the
    //  testbench directly in the memory array)
    logic unused_err_inj;
    assign unused_err_inj = 1'b0 && (err_inj_i & |err_inj_msk_i);
    //  }}}

    //  Simulation-only fault injection (see hpdcache_sram_fault_inj.svh)
    //  {{{
`ifdef HPDCACHE_FAULT_INJ
    localparam int unsigned FI_ENTRY_BITS = HAM_CW_SIZE;
    localparam int unsigned FI_NCW = 1;
    localparam int unsigned FI_CW_BITS = HAM_CW_SIZE;

    function automatic int unsigned fi_bit_pos(int unsigned cw, int unsigned c);
        return cw*HAM_CW_SIZE + c;
    endfunction

`include "hpdcache_sram_fault_inj.svh"
`endif
    //  }}}

endmodule : hpdcache_sram_watomenable_ecc_1rw
// vim: ts=4 : sts=4 : sw=4 : et : tw=100 : spell : spelllang=en
