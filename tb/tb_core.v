`timescale 1ns/1ps
module tb_core;
    reg clk = 0, rst_n = 0;
    always #5 clk = ~clk;

    reg  [31:0] imem [0:255], dmem [0:255];
    wire [31:0] iaddr, daddr, wdata;
    wire [3:0]  wstrb;
    wire        halt;

    rv32im_core dut (.clk(clk), .rst_n(rst_n), .imem_addr(iaddr),
        .imem_rdata(imem[iaddr[9:2]]), .dmem_addr(daddr), .dmem_wdata(wdata),
        .dmem_wstrb(wstrb), .dmem_rdata(dmem[daddr[9:2]]), .halt(halt));

    integer i, errors = 0, cycles = 0;
    always @(posedge clk) begin
        for (i = 0; i < 4; i = i + 1)
            if (wstrb[i]) dmem[daddr[9:2]][8*i +: 8] <= wdata[8*i +: 8];
        if (rst_n) cycles = cycles + 1;
    end

    task check(input [4:0] r, input [31:0] exp);
        if (dut.u_rf.x[r] !== exp) begin
            $display("FAIL x%0d = %0d, expected %0d", r, dut.u_rf.x[r], exp);
            errors = errors + 1;
        end
    endtask

    initial begin
        for (i = 0; i < 256; i = i + 1) begin imem[i] = 32'h13; dmem[i] = 0; end
        imem[0] = 32'h06400093;   // addi x1,x0,100
        imem[1] = 32'h00700113;   // addi x2,x0,7
        imem[2] = 32'h022081B3;   // mul  x3,x1,x2
        imem[3] = 32'h0221C233;   // div  x4,x3,x2
        imem[4] = 32'h00402023;   // sw   x4,0(x0)
        imem[5] = 32'h00002283;   // lw   x5,0(x0)
        imem[6] = 32'h00228333;   // add  x6,x5,x2
        imem[7] = 32'h00630463;   // beq  x6,x6,+8
        imem[8] = 32'h00000313;   // addi x6,x0,0
        imem[9] = 32'h00100073;   // ebreak
        repeat (3) @(negedge clk);
        rst_n = 1;
        wait (halt);
        @(negedge clk);
        check(3, 700); check(4, 100); check(5, 100); check(6, 107);
        if (errors == 0) $display("PASS in %0d cycles", cycles);
        $finish;
    end

    initial begin #10000 $display("TIMEOUT"); $finish; end
endmodule