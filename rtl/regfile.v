module regfile (
    input         clk, we,
    input  [4:0]  rs1, rs2, rd,
    input  [31:0] wd,
    output [31:0] rd1, rd2
);
    reg [31:0] x [0:31];
    always @(posedge clk)
        if (we && rd != 0) x[rd] <= wd;

    assign rd1 = (rs1 == 0) ? 32'b0 : (we && rd == rs1) ? wd : x[rs1];
    assign rd2 = (rs2 == 0) ? 32'b0 : (we && rd == rs2) ? wd : x[rs2];
endmodule