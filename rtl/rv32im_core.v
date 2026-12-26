// 5-stage RV32IM core with 64-entry BTB and 2-bit branch predictor
module rv32im_core #(parameter BP = 1) (
    input             clk, rst_n,
    output     [31:0] imem_addr,
    input      [31:0] imem_rdata,
    output     [31:0] dmem_addr,
    output reg [31:0] dmem_wdata,
    output reg [3:0]  dmem_wstrb,
    input      [31:0] dmem_rdata,
    output            halt
);
    localparam LOAD=7'h03, OPIMM=7'h13, AUIPC=7'h17, STORE=7'h23, OP=7'h33,
               LUI=7'h37, BRANCH=7'h63, JALR=7'h67, JAL=7'h6F;
    localparam NOP = 32'h00000013;

    wire stall_md, stall_lu, redirect;
    wire [31:0] target;

    // ---------------- IF + branch predictor ----------------
    reg [31:0] pc, id_pc, id_ir;
    reg        id_pred;
    assign imem_addr = pc;

    reg [63:0] btb_valid;
    reg [23:0] btb_tag [0:63];
    reg [31:0] btb_tgt [0:63];
    reg [1:0]  btb_cnt [0:63];

    wire [5:0] if_idx = pc[7:2];
    wire if_hit = btb_valid[if_idx] && (btb_tag[if_idx] == pc[31:8]);
    wire pred   = (BP != 0) && if_hit && btb_cnt[if_idx][1];

    always @(posedge clk) begin
        if (!rst_n) begin
            pc <= 0; id_pc <= 0; id_ir <= NOP; id_pred <= 0;
        end else if (redirect) begin
            pc <= target; id_ir <= NOP; id_pred <= 0;
        end else if (!(stall_md || stall_lu)) begin
            pc <= pred ? btb_tgt[if_idx] : pc + 4;
            id_pc <= pc; id_ir <= imem_rdata; id_pred <= pred;
        end
    end

    // ---------------- ID ----------------
    wire [6:0] opc = id_ir[6:0];
    wire [4:0] rs1 = id_ir[19:15], rs2 = id_ir[24:20], rd = id_ir[11:7];
    wire [2:0] f3  = id_ir[14:12];

    reg [31:0] imm;
    always @(*) begin
        case (opc)
            STORE:      imm = {{20{id_ir[31]}}, id_ir[31:25], id_ir[11:7]};
            BRANCH:     imm = {{20{id_ir[31]}}, id_ir[7], id_ir[30:25], id_ir[11:8], 1'b0};
            LUI, AUIPC: imm = {id_ir[31:12], 12'b0};
            JAL:        imm = {{12{id_ir[31]}}, id_ir[19:12], id_ir[20], id_ir[30:21], 1'b0};
            default:    imm = {{20{id_ir[31]}}, id_ir[31:20]};
        endcase
    end

    wire is_md = (opc == OP) && (id_ir[31:25] == 7'b0000001);
    wire wr_en = (opc == OP || opc == OPIMM || opc == LOAD || opc == LUI ||
                  opc == AUIPC || opc == JAL || opc == JALR);
    wire use1  = (opc == OP || opc == OPIMM || opc == LOAD || opc == STORE ||
                  opc == BRANCH || opc == JALR);
    wire use2  = (opc == OP || opc == STORE || opc == BRANCH);
    wire alt   = id_ir[30] && (opc == OP || (opc == OPIMM && f3 == 3'b101));
    wire [3:0] aluop = (opc == OP || opc == OPIMM) ? {alt, f3} : 4'b0000;

    wire [31:0] r1, r2;
    reg         wb_we;
    reg  [4:0]  wb_rd;
    reg  [31:0] wb_data;
    regfile u_rf (.clk(clk), .we(wb_we), .rs1(rs1), .rs2(rs2), .rd(wb_rd),
                  .wd(wb_data), .rd1(r1), .rd2(r2));

    // ---------------- ID/EX ----------------
    reg [31:0] ex_pc, ex_r1, ex_r2, ex_imm;
    reg [6:0]  ex_opc;
    reg [4:0]  ex_rs1, ex_rs2, ex_rd;
    reg [2:0]  ex_f3;
    reg [3:0]  ex_aluop;
    reg        ex_we, ex_md, ex_halt, ex_pred;

    assign stall_lu = (ex_opc == LOAD) && (ex_rd != 0) &&
                      ((use1 && rs1 == ex_rd) || (use2 && rs2 == ex_rd));

    // control: flushed
    always @(posedge clk) begin
        if (!rst_n || redirect || (stall_lu && !stall_md)) begin
            ex_opc <= OPIMM; ex_we <= 0; ex_md <= 0; ex_halt <= 0; ex_rd <= 0;
        end else if (!stall_md) begin
            ex_opc <= opc; ex_we <= wr_en; ex_md <= is_md; ex_rd <= rd;
            ex_halt <= (id_ir == 32'h00100073);
        end
    end

    // data: no flush needed
    always @(posedge clk) begin
        if (!stall_md) begin
            ex_rs1 <= rs1; ex_rs2 <= rs2; ex_r1 <= r1; ex_r2 <= r2;
            ex_imm <= imm; ex_pc <= id_pc; ex_f3 <= f3; ex_aluop <= aluop;
            ex_pred <= id_pred;
        end else begin
            if (wb_we && wb_rd != 0 && wb_rd == ex_rs1) ex_r1 <= wb_data;
            if (wb_we && wb_rd != 0 && wb_rd == ex_rs2) ex_r2 <= wb_data;
        end
    end

    // ---------------- EX ----------------
    reg [31:0] mem_res, mem_sdata;
    reg [4:0]  mem_rd;
    reg [2:0]  mem_f3;
    reg        mem_we, mem_load, mem_store, mem_halt;

    wire [31:0] fa = (mem_we && mem_rd != 0 && mem_rd == ex_rs1) ? mem_res :
                     (wb_we  && wb_rd  != 0 && wb_rd  == ex_rs1) ? wb_data : ex_r1;
    wire [31:0] fb = (mem_we && mem_rd != 0 && mem_rd == ex_rs2) ? mem_res :
                     (wb_we  && wb_rd  != 0 && wb_rd  == ex_rs2) ? wb_data : ex_r2;

    wire [31:0] opa = (ex_opc == LUI)   ? 32'b0 :
                      (ex_opc == AUIPC) ? ex_pc : fa;
    wire [31:0] opb = (ex_opc == OP)    ? fb : ex_imm;

    wire [31:0] alu_y, md_y;
    wire        md_busy, md_done;
    alu u_alu (.a(opa), .b(opb), .op(ex_aluop), .y(alu_y));
    muldiv u_md (.clk(clk), .rst_n(rst_n), .start(ex_md), .f3(ex_f3),
                 .a(fa), .b(fb), .busy(md_busy), .done(md_done), .result(md_y));
    assign stall_md = ex_md && !md_done;

    reg take;
    always @(*) begin
        case (ex_f3)
            3'b000:  take = (fa == fb);
            3'b001:  take = (fa != fb);
            3'b100:  take = ($signed(fa) <  $signed(fb));
            3'b101:  take = ($signed(fa) >= $signed(fb));
            3'b110:  take = (fa <  fb);
            3'b111:  take = (fa >= fb);
            default: take = 0;
        endcase
    end

    // flush only when the prediction was wrong (JALR is never predicted)
    wire is_cf = (ex_opc == BRANCH) || (ex_opc == JAL);
    wire taken = (ex_opc == JAL) || (ex_opc == BRANCH && take);
    assign redirect = (ex_opc == JALR) || (is_cf && (taken != ex_pred));
    assign target   = (ex_opc == JALR) ? ((fa + ex_imm) & ~32'd1) :
                      taken ? (ex_pc + ex_imm) : (ex_pc + 4);

    // predictor update
    wire [5:0] ex_idx = ex_pc[7:2];
    wire ex_hit = btb_valid[ex_idx] && (btb_tag[ex_idx] == ex_pc[31:8]);
    always @(posedge clk) begin
        if (!rst_n) begin
            btb_valid <= 64'b0;
        end else if (is_cf && ex_hit) begin
            if (taken && btb_cnt[ex_idx] != 2'b11)
                btb_cnt[ex_idx] <= btb_cnt[ex_idx] + 1;
            else if (!taken && btb_cnt[ex_idx] != 2'b00)
                btb_cnt[ex_idx] <= btb_cnt[ex_idx] - 1;
        end else if (is_cf && taken) begin
            btb_valid[ex_idx] <= 1'b1;
            btb_tag[ex_idx]   <= ex_pc[31:8];
            btb_tgt[ex_idx]   <= ex_pc + ex_imm;
            btb_cnt[ex_idx]   <= 2'b10;
        end
    end

    wire [31:0] ex_res = ex_md ? md_y :
                         (ex_opc == JAL || ex_opc == JALR) ? ex_pc + 4 : alu_y;

    // ---------------- EX/MEM ----------------
    always @(posedge clk) begin
        if (!rst_n || stall_md) begin
            mem_we <= 0; mem_load <= 0; mem_store <= 0; mem_halt <= 0;
            mem_rd <= 0; mem_res <= 0; mem_sdata <= 0; mem_f3 <= 0;
        end else begin
            mem_we <= ex_we; mem_rd <= ex_rd; mem_f3 <= ex_f3;
            mem_load <= (ex_opc == LOAD); mem_store <= (ex_opc == STORE);
            mem_res <= ex_res; mem_sdata <= fb; mem_halt <= ex_halt;
        end
    end

    // ---------------- MEM ----------------
    assign dmem_addr = mem_res;
    always @(*) begin
        dmem_wdata = mem_sdata;
        dmem_wstrb = 4'b0000;
        if (mem_store) case (mem_f3)
            3'b000: begin dmem_wdata = {4{mem_sdata[7:0]}};
                          dmem_wstrb = 4'b0001 << mem_res[1:0]; end
            3'b001: begin dmem_wdata = {2{mem_sdata[15:0]}};
                          dmem_wstrb = mem_res[1] ? 4'b1100 : 4'b0011; end
            3'b010: dmem_wstrb = 4'b1111;
            default: ;
        endcase
    end

    wire [31:0] sh = dmem_rdata >> {mem_res[1:0], 3'b000};
    reg  [31:0] ld;
    always @(*) begin
        case (mem_f3)
            3'b000:  ld = {{24{sh[7]}},  sh[7:0]};
            3'b001:  ld = {{16{sh[15]}}, sh[15:0]};
            3'b100:  ld = {24'b0, sh[7:0]};
            3'b101:  ld = {16'b0, sh[15:0]};
            default: ld = sh;
        endcase
    end

    // ---------------- WB ----------------
    reg wb_halt;
    always @(posedge clk) begin
        if (!rst_n) begin
            wb_we <= 0; wb_rd <= 0; wb_data <= 0; wb_halt <= 0;
        end else begin
            wb_we <= mem_we; wb_rd <= mem_rd; wb_halt <= mem_halt;
            wb_data <= mem_load ? ld : mem_res;
        end
    end
    assign halt = wb_halt;
endmodule