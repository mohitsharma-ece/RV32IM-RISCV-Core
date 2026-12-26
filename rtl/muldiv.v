module muldiv (
    input             clk, rst_n, start,
    input      [2:0]  f3,
    input      [31:0] a, b,
    output reg        busy, done,
    output reg [31:0] result
);
    reg [31:0] ra, rb, q, rem, d;
    reg [2:0]  op;
    reg [4:0]  cnt;
    reg        neg_q, neg_r;

    wire sa = (op != 3'b011) & ra[31];
    wire sb = (op[1] == 1'b0) & rb[31];
    wire signed [65:0] prod = $signed({sa, ra}) * $signed({sb, rb});

    wire        sgn   = ~f3[0];
    wire [32:0] trial = {rem, q[31]};
    wire        fits  = trial >= {1'b0, d};
    wire [32:0] diff  = trial - {1'b0, d};
    wire [31:0] q_n   = {q[30:0], fits};
    wire [31:0] rem_n = fits ? diff[31:0] : trial[31:0];

    always @(posedge clk) begin
        if (!rst_n) begin
            busy <= 0; done <= 0;
        end else begin
            done <= 0;
            if (start && !busy && !done) begin
                busy <= 1; op <= f3; ra <= a; rb <= b; cnt <= 0; rem <= 0;
                q     <= (sgn && a[31]) ? -a : a;
                d     <= (sgn && b[31]) ? -b : b;
                neg_q <= sgn && (a[31] ^ b[31]) && (b != 0);
                neg_r <= sgn && a[31];
            end else if (busy) begin
                if (!op[2]) begin
                    result <= (op == 3'b000) ? prod[31:0] : prod[63:32];
                    busy <= 0; done <= 1;
                end else begin
                    q <= q_n; rem <= rem_n; cnt <= cnt + 1;
                    if (cnt == 5'd31) begin
                        result <= op[1] ? (neg_r ? -rem_n : rem_n)
                                        : (neg_q ? -q_n : q_n);
                        busy <= 0; done <= 1;
                    end
                end
            end
        end
    end
endmodule