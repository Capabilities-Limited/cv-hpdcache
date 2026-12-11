/* SPDX-License-Identifier: Apache-2.0 WITH SHL-2.1 */
module hpdcache_data_sram_ecc_case #(
    parameter int unsigned WIDTH = 64
) (
    output bit done
);
    localparam int unsigned ATOM = WIDTH >= 8 ? 8 : WIDTH;
    localparam int unsigned ENABLES = (WIDTH + ATOM - 1) / ATOM;

    bit clk, rst_n, cs, we;
    logic [1:0] addr;
    logic [1:0][WIDTH-1:0] wdata, rdata;
    logic [1:0][ENABLES-1:0] wbyteenable;
    logic [1:0] err_cor, err_unc;

    hpdcache_sram_wbyteenable #(
        .ADDR_SIZE (2), .DATA_SIZE (WIDTH), .NDATA (2), .ECC_EN (1'b1)
    ) dut (
        .clk, .rst_n, .cs, .we, .addr, .wdata, .wbyteenable, .rdata,
        .err_inj_i (1'b0), .err_inj_msk_i ('0), .err_cor_o (err_cor), .err_unc_o (err_unc)
    );

    task automatic access(input bit wr, input logic [1:0] mask = '0);
        cs = 1;
        we = wr;
        addr = 0;
        wbyteenable = {{ENABLES{mask[1]}}, {ENABLES{mask[0]}}};
        #1 clk = 1;
        #1 clk = 0;
    endtask

    initial begin
        rst_n = 1;
        wdata = {WIDTH'('0), WIDTH'('1)};
        access(1, 2'b11);
        wdata = '1;
        access(1, 2'b10);
        wdata = '0;
        access(1, 2'b00);
        access(0);
        assert (rdata === '1 && err_cor === '0 && err_unc === '0);

        dut.gen_sram_ecc.ram_i.i_ecc.gen_byte_ram.i_sram.mem[0][0] ^= 1'b1;
        if (WIDTH == 128) begin
            // One error in each 64-bit codeword is correctable.
            dut.gen_sram_ecc.ram_i.i_ecc.gen_byte_ram.i_sram.mem[0][64] ^= 1'b1;
        end
        access(0);
        assert (rdata === '1 && err_cor === 2'b01 && err_unc === '0);

        dut.gen_sram_ecc.ram_i.i_ecc.gen_byte_ram.i_sram.mem[0][1] ^= 1'b1;
        access(0);
        assert (rdata[1] === '1 && err_cor === '0 && err_unc === 2'b01);
        done = 1;
    end
endmodule

module hpdcache_data_sram_ecc_tb;
    wire [6:0] done;
    hpdcache_data_sram_ecc_case #(1)   ham_tag  (done[0]);
    hpdcache_data_sram_ecc_case #(8)   ham_byte (done[1]);
    hpdcache_data_sram_ecc_case #(29)  hsiao_29 (done[2]);
    hpdcache_data_sram_ecc_case #(32)  hsiao_32 (done[3]);
    hpdcache_data_sram_ecc_case #(48)  hsiao_48 (done[4]);
    hpdcache_data_sram_ecc_case #(64)  hsiao_64 (done[5]);
    hpdcache_data_sram_ecc_case #(128) hsiao_128(done[6]);

    initial begin
        wait (&done);
        $display("Data SRAM ECC tests passed");
        $finish;
    end
endmodule
