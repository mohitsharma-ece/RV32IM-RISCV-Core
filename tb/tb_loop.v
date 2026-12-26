`timescale 1ns/1ps
module tb_loop;
    reg clk = 0, rst_n = 0;
    always #5 clk = ~clk;

    reg  [31:0] imem [0:255];
    wire [31:0] a0, a1;
    wire        h0, h1;

    rv32im_core #(.BP(0)) u0 (.clk(clk), .rst_n(rst_n), .imem_addr(a0),
        .imem_rdata(imem[a0[9:2]]), .dmem_addr(), .dmem_wdata(),
        .dmem_wstrb(), .dmem_rdata(32'b0), .halt(h0));
    rv32im_core #(.BP(1)) u1 (.clk(clk), .rst_n(rst_n), .imem_addr(a1),
        .imem_rdata(imem[a1[9:2]]), .dmem_addr(), .dmem_wdata(),
        .dmem_wstrb(), .dmem_rdata(32'b0), .halt(h1));

    integer i, c0 = 0, c1 = 0;
    reg d0 = 0, d1 = 0;
    always @(posedge clk) if (rst_n) begin
        if (h0) d0 = 1;
        if (h1) d1 = 1;
        if (!d0) c0 = c0 + 1;
        if (!d1) c1 = c1 + 1;
    end

    initial begin
        for (i = 0; i < 256; i = i + 1) imem[i] = 32'h13;
        imem[0] = 32'h00000093;   // addi x1,x0,0
        imem[1] = 32'h00100113;   // addi x2,x0,1
        imem[2] = 32'h06500193;   // addi x3,x0,101
        imem[3] = 32'h002080B3;   // add  x1,x1,x2
        imem[4] = 32'h00110113;   // addi x2,x2,1
        imem[5] = 32'hFE311CE3;   // bne  x2,x3,-8
        imem[6] = 32'h00100073;   // ebreak
        repeat (3) @(negedge clk);
        rst_n = 1;
        wait (d0 && d1);
        @(negedge clk);
        if (u0.u_rf.x[1] === 5050 && u1.u_rf.x[1] === 5050)
            $display("PASS: no predictor %0d cycles, predictor %0d cycles", c0, c1);
        else
            $display("FAIL: x1 = %0d and %0d", u0.u_rf.x[1], u1.u_rf.x[1]);
        $finish;
    end

    initial begin #100000 $display("TIMEOUT"); $finish; end
endmodule