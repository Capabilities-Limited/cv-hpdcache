/*
 *  SPDX-License-Identifier: Apache-2.0 WITH SHL-2.1
 */
/*
 *  Description   : Blackbox model of a 1RW SRAM with write atom enable and ECC.
 *                  One SECDED code protects the row. Errors are reported on
 *                  all atoms. The output holds the last read across writes.
 */
(* black_box *) module hpdcache_sram_watomenable_ecc_1rw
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

endmodule
