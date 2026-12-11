/*
 *  Copyright 2023 Commissariat a l'Energie Atomique et aux Energies Alternatives (CEA)
 *  Copyright 2025 Univ. Grenoble Alpes, Inria, TIMA Laboratory
 *
 *  SPDX-License-Identifier: Apache-2.0 WITH SHL-2.1
 */
/*
 *  Authors       : Cesar Fuguet
 *  Creation Date : December, 2025
 *  Description   : Behavioral model of a 1RW SRAM with write byte enable and ECC
 *  History       :
 */
module hpdcache_sram_wbyteenable_ecc_1rw
#(
    parameter int unsigned ADDR_SIZE = 0,
    parameter int unsigned DATA_SIZE = 0,
    parameter int unsigned DEPTH = 2**ADDR_SIZE,
    parameter int unsigned ATOM_SIZE = DATA_SIZE >= 8 ? 8 : DATA_SIZE,
    parameter int unsigned NDATA = 1
)
(
    input  logic                                                    clk,
    input  logic                                                    rst_n,
    input  logic                                                    cs,
    input  logic                                                    we,
    input  logic [ADDR_SIZE-1:0]                                    addr,
    input  logic [NDATA-1:0][DATA_SIZE-1:0]                         wdata,
    input  logic [NDATA-1:0][(DATA_SIZE+ATOM_SIZE-1)/ATOM_SIZE-1:0] wbyteenable,
    output logic [NDATA-1:0][DATA_SIZE-1:0]                         rdata,

    input  logic                                                    err_inj_i,
    input  logic [NDATA-1:0][DATA_SIZE-1:0]                         err_inj_msk_i,
    output logic [NDATA-1:0]                                        err_cor_o,
    output logic [NDATA-1:0]                                        err_unc_o
);

    logic [NDATA-1:0] word_enable;

    for (genvar i = 0; i < NDATA; i++) begin : gen_word_enable
        assign word_enable[i] = |wbyteenable[i];

`ifndef HPDCACHE_ASSERT_OFF
        byteenable_all_set_assert: assert property (@(posedge clk) disable iff (rst_n !== 1'b1)
            (cs && we && word_enable[i]) |-> (&wbyteenable[i])) else
            $warning("partial write (sparse byteenable) not supported when implementing ECC");
`endif
    end

    hpdcache_sram_watomenable_ecc_1rw #(
        .ADDR_SIZE    (ADDR_SIZE),
        .DATA_SIZE    (DATA_SIZE),
        .DEPTH        (DEPTH),
        .ATOM_SIZE    (DATA_SIZE),
        .NDATA        (NDATA),
        .MERGE_WRITES (1'b0)
    ) i_ecc (
        .clk, .rst_n, .cs, .we, .addr, .wdata, .rdata,
        .watomenable (word_enable),
        .err_inj_i, .err_inj_msk_i, .err_cor_o, .err_unc_o
    );

endmodule
