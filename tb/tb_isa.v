`timescale 1ns/1ps
module tb_isa;
    reg clk = 0, rst_n = 0;
    always #5 clk = ~clk;

    reg  [31:0] imem [0:1023], dmem [0:511], expv [0:255];
    wire [31:0] ia, da, wd;
    wire [3:0]  ws;
    wire        halt;

    rv32im_core dut (.clk(clk), .rst_n(rst_n), .imem_addr(ia),
        .imem_rdata(imem[ia[11:2]]), .dmem_addr(da), .dmem_wdata(wd),
        .dmem_wstrb(ws), .dmem_rdata(dmem[da[10:2]]), .halt(halt));

    integer k, n = 0, t = 0, errors = 0;
    always @(posedge clk)
        for (k = 0; k < 4; k = k + 1)
            if (ws[k]) dmem[da[10:2]][8*k +: 8] <= wd[8*k +: 8];

    // ---- instruction encoders ----
    function [31:0] enc_r(input [6:0] f7, input [4:0] rs2, input [4:0] rs1,
                          input [2:0] f3, input [4:0] rd);
        enc_r = {f7, rs2, rs1, f3, rd, 7'h33};
    endfunction
    function [31:0] enc_i(input [11:0] im, input [4:0] rs1, input [2:0] f3,
                          input [4:0] rd, input [6:0] op);
        enc_i = {im, rs1, f3, rd, op};
    endfunction
    function [31:0] enc_s(input [11:0] im, input [4:0] rs2, input [4:0] rs1,
                          input [2:0] f3);
        enc_s = {im[11:5], rs2, rs1, f3, im[4:0], 7'h23};
    endfunction
    function [31:0] enc_b(input [12:0] im, input [4:0] rs2, input [4:0] rs1,
                          input [2:0] f3);
        enc_b = {im[12], im[10:5], rs2, rs1, f3, im[4:1], im[11], 7'h63};
    endfunction

    // ---- program builders ----
    task emit(input [31:0] ins); begin imem[n] = ins; n = n + 1; end endtask

    task li(input [4:0] rd, input [31:0] v);
        reg [31:0] up;
        begin
            up = v + 32'h800;
            emit({up[31:12], rd, 7'h37});
            emit(enc_i(v[11:0], rd, 3'b000, rd, 7'h13));
        end
    endtask

    // store register r and remember what it should be
    task chk(input [4:0] r, input [31:0] e);
        begin emit(enc_s(t*4, r, 0, 3'b010)); expv[t] = e; t = t + 1; end
    endtask

    task rop(input [6:0] f7, input [2:0] f3, input [31:0] e);
        begin emit(enc_r(f7, 2, 1, f3, 3)); chk(3, e); end
    endtask
    task iop(input [11:0] im, input [2:0] f3, input [31:0] e);
        begin emit(enc_i(im, 1, f3, 3, 7'h13)); chk(3, e); end
    endtask
    task load(input [11:0] a, input [2:0] f3, input [31:0] e);
        begin emit(enc_i(a, 0, f3, 3, 7'h03)); chk(3, e); end
    endtask
    // result 2 = branch taken, 3 = not taken
    task br(input [2:0] f3, input [4:0] r1, input [4:0] r2, input [31:0] e);
        begin
            emit(enc_i(0, 0, 0, 3, 7'h13));
            emit(enc_b(8, r2, r1, f3));
            emit(enc_i(1, 3, 0, 3, 7'h13));
            emit(enc_i(2, 3, 0, 3, 7'h13));
            chk(3, e);
        end
    endtask

    integer p;
    initial begin
        for (k = 0; k < 1024; k = k + 1) imem[k] = 32'h13;
        for (k = 0; k < 512; k = k + 1) dmem[k] = 0;

        li(1, 32'hFFFFFFF9);   // A = -7
        li(2, 32'd3);          // B = 3

        // register-register (tests 0-9)
        rop(7'h00, 0, 32'hFFFFFFFC);  rop(7'h20, 0, 32'hFFFFFFF6);
        rop(7'h00, 1, 32'hFFFFFFC8);  rop(7'h00, 2, 32'd1);
        rop(7'h00, 3, 32'd0);         rop(7'h00, 4, 32'hFFFFFFFA);
        rop(7'h00, 5, 32'h1FFFFFFF);  rop(7'h20, 5, 32'hFFFFFFFF);
        rop(7'h00, 6, 32'hFFFFFFFB);  rop(7'h00, 7, 32'd1);

        // M extension (tests 10-17)
        rop(7'h01, 0, 32'hFFFFFFEB);  rop(7'h01, 1, 32'hFFFFFFFF);
        rop(7'h01, 2, 32'hFFFFFFFF);  rop(7'h01, 3, 32'd2);
        rop(7'h01, 4, 32'hFFFFFFFE);  rop(7'h01, 5, 32'h55555553);
        rop(7'h01, 6, 32'hFFFFFFFF);  rop(7'h01, 7, 32'd0);

        // divide by zero and overflow (tests 18-21)
        emit(enc_r(1, 0, 1, 4, 3)); chk(3, 32'hFFFFFFFF);
        emit(enc_r(1, 0, 1, 6, 3)); chk(3, 32'hFFFFFFF9);
        li(4, 32'h80000000); li(5, 32'hFFFFFFFF);
        emit(enc_r(1, 5, 4, 4, 3)); chk(3, 32'h80000000);
        emit(enc_r(1, 5, 4, 6, 3)); chk(3, 32'd0);

        // immediates (tests 22-30)
        iop(12'd10,  0, 32'd3);         iop(12'd0,   2, 32'd1);
        iop(12'd1,   3, 32'd0);         iop(12'hFFF, 4, 32'd6);
        iop(12'd6,   6, 32'hFFFFFFFF);  iop(12'h00F, 7, 32'd9);
        iop(12'h004, 1, 32'hFFFFFF90);  iop(12'h004, 5, 32'h0FFFFFFF);
        iop(12'h404, 5, 32'hFFFFFFFF);

        // LUI, AUIPC, x0 (tests 31-33)
        emit({20'h12345, 5'd3, 7'h37}); chk(3, 32'h12345000);
        p = n * 4;
        emit({20'h00001, 5'd3, 7'h17}); chk(3, p + 32'h1000);
        emit(enc_i(5, 0, 0, 0, 7'h13)); chk(0, 32'd0);

        // loads (tests 34-40)
        li(4, 32'h8899AABB);
        emit(enc_s(12'h400, 4, 0, 2));
        load(12'h400, 0, 32'hFFFFFFBB); load(12'h400, 4, 32'h000000BB);
        load(12'h400, 1, 32'hFFFFAABB); load(12'h400, 5, 32'h0000AABB);
        load(12'h403, 0, 32'hFFFFFF88); load(12'h402, 1, 32'hFFFF8899);
        load(12'h400, 2, 32'h8899AABB);

        // byte and half stores (test 41)
        li(5, 32'h11223344);
        emit(enc_s(12'h405, 5, 0, 0));
        emit(enc_s(12'h406, 5, 0, 1));
        load(12'h404, 2, 32'h33444400);

        // branches (tests 42-53)
        br(0, 1, 1, 2); br(0, 1, 2, 3);
        br(1, 1, 2, 2); br(1, 1, 1, 3);
        br(4, 1, 2, 2); br(4, 2, 1, 3);
        br(5, 2, 1, 2); br(5, 1, 2, 3);
        br(6, 2, 1, 2); br(6, 1, 2, 3);
        br(7, 1, 2, 2); br(7, 2, 1, 3);

        // JAL (tests 54-55)
        emit(enc_i(0, 0, 0, 3, 7'h13));
        p = n * 4;
        emit({1'b0, 10'd4, 1'b0, 8'd0, 5'd6, 7'h6F});   // jal x6,+8
        emit(enc_i(1, 3, 0, 3, 7'h13));
        chk(6, p + 4); chk(3, 0);

        // JALR with odd offset (tests 56-57)
        p = n * 4;
        emit({20'd0, 5'd7, 7'h17});                     // auipc x7,0
        emit(enc_i(13, 7, 0, 6, 7'h67));                // jalr x6,13(x7)
        emit(enc_i(1, 3, 0, 3, 7'h13));
        chk(6, p + 8); chk(3, 0);

        // nested loops for the predictor (test 58)
        emit(enc_i(0, 0, 0, 8, 7'h13));
        emit(enc_i(5, 0, 0, 9, 7'h13));
        emit(enc_i(10, 0, 0, 10, 7'h13));
        emit(enc_i(1, 8, 0, 8, 7'h13));
        emit(enc_i(12'hFFF, 10, 0, 10, 7'h13));
        emit(enc_b(-8, 0, 10, 1));
        emit(enc_i(12'hFFF, 9, 0, 9, 7'h13));
        emit(enc_b(-20, 0, 9, 1));
        chk(8, 32'd50);

        emit(32'h00100073);    // ebreak

        repeat (3) @(negedge clk);
        rst_n = 1;
        wait (halt);
        repeat (2) @(negedge clk);

        for (k = 0; k < t; k = k + 1)
            if (dmem[k] !== expv[k]) begin
                $display("FAIL test %0d: got %h, expected %h", k, dmem[k], expv[k]);
                errors = errors + 1;
            end
        $display("ISA TEST: %0d of %0d passed", t - errors, t);
        $finish;
    end

    initial begin #200000 $display("TIMEOUT"); $finish; end
endmodule