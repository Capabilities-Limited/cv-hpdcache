/* SPDX-License-Identifier: Apache-2.0 WITH SHL-2.1 */
module hpdcache_user_sram_ecc_tb;
    bit clk;
    bit rst_n;
    bit cs, we;
    logic [1:0] addr;
    logic [7:0] wdata, watomenable, rdata, err_cor, err_unc;

    hpdcache_sram_watomenable #(
        .ADDR_SIZE (2),
        .DATA_SIZE (8),
        .ATOM_SIZE (1),
        .ECC_EN    (1'b1)
    ) dut (
        .clk, .rst_n, .cs, .we, .addr, .wdata, .watomenable, .rdata,
        .err_inj_i (1'b0), .err_inj_msk_i ('0),
        .err_cor_o (err_cor), .err_unc_o (err_unc)
    );

    task automatic tick;
        #1 clk = 1;
        #1 clk = 0;
    endtask

    task automatic access(input bit write, input logic [1:0] index,
                          input logic [7:0] data = '0, input logic [7:0] mask = '0);
        cs = 1;
        we = write;
        addr = index;
        wdata = data;
        watomenable = mask;
        tick();
    endtask

    initial begin
        tick();
        rst_n = 1;
        access(1, 0, 8'ha5, '1);
        access(1, 1, 8'h5a, '1);
        access(0, 0);
        assert (rdata === 8'ha5);
        access(1, 1, 8'h07, 8'h0f);
        assert (rdata === 8'ha5);
        access(0, 1);
        assert (rdata === 8'h57);
        access(1, 1, 8'hb0, 8'hf0);
        assert (rdata === 8'h57);
        dut.gen_sram_ecc.ram_i.gen_atom_ram.i_sram.mem[1] ^= 13'h1;
        access(0, 1);
        assert (rdata === 8'hb7 && err_cor === '1 && err_unc === '0);
        access(1, 1, 8'h04, 8'h0f);
        access(0, 1);
        assert (rdata === 8'hb4 && err_cor === '0 && err_unc === '0);
        dut.gen_sram_ecc.ram_i.gen_atom_ram.i_sram.mem[1] ^= 13'h3;
        access(0, 1);
        assert (rdata === '0 && err_unc === '1);
        access(1, 1, 8'hf0, 8'hf0);
        access(0, 1);
        assert (rdata === '0 && err_unc === '1);
        access(1, 1, 8'h42, '1);
        access(0, 1);
        assert (rdata === 8'h42 && err_unc === '0);
        $display("User SRAM row ECC tests passed");
        $finish;
    end
endmodule
