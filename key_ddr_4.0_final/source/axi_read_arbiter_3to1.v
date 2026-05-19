`timescale 1ns / 1ps

module axi_read_arbiter_3to1 #(
    parameter ADDR_WIDTH = 28,
    parameter DATA_WIDTH = 256,
    parameter ID_WIDTH   = 4
)(
    input  wire clk, input  wire rst_n,

    // Master 0 (优先级轮询通道 0)
    input  wire [ADDR_WIDTH-1:0] m0_araddr, input  wire [ID_WIDTH-1:0] m0_arid,
    input  wire [3:0] m0_arlen, input  wire [2:0] m0_arsize, input  wire [1:0] m0_arburst,
    input  wire m0_arvalid, output wire m0_arready,
    output wire [DATA_WIDTH-1:0] m0_rdata, output wire [ID_WIDTH-1:0] m0_rid,
    output wire [1:0] m0_rresp, output wire m0_rlast, output wire m0_rvalid, input  wire m0_rready,

    // Master 1 (优先级轮询通道 1)
    input  wire [ADDR_WIDTH-1:0] m1_araddr, input  wire [ID_WIDTH-1:0] m1_arid,
    input  wire [3:0] m1_arlen, input  wire [2:0] m1_arsize, input  wire [1:0] m1_arburst,
    input  wire m1_arvalid, output wire m1_arready,
    output wire [DATA_WIDTH-1:0] m1_rdata, output wire [ID_WIDTH-1:0] m1_rid,
    output wire [1:0] m1_rresp, output wire m1_rlast, output wire m1_rvalid, input  wire m1_rready,

    // Master 2 (新增！优先级轮询通道 2)
    input  wire [ADDR_WIDTH-1:0] m2_araddr, input  wire [ID_WIDTH-1:0] m2_arid,
    input  wire [3:0] m2_arlen, input  wire [2:0] m2_arsize, input  wire [1:0] m2_arburst,
    input  wire m2_arvalid, output wire m2_arready,
    output wire [DATA_WIDTH-1:0] m2_rdata, output wire [ID_WIDTH-1:0] m2_rid,
    output wire [1:0] m2_rresp, output wire m2_rlast, output wire m2_rvalid, input  wire m2_rready,

    // Slave (接 DDR 控制器)
    output wire [ADDR_WIDTH-1:0] s_araddr, output wire [ID_WIDTH-1:0] s_arid,
    output wire [3:0] s_arlen, output wire [2:0] s_arsize, output wire [1:0] s_arburst,
    output wire s_arvalid, input  wire s_arready,
    input  wire [DATA_WIDTH-1:0] s_rdata, input  wire [ID_WIDTH-1:0] s_rid,
    input  wire [1:0] s_rresp, input  wire s_rlast, input  wire s_rvalid, output wire s_rready
);

    localparam S_IDLE    = 3'd0;
    localparam S_GRANT_0 = 3'd1;
    localparam S_GRANT_1 = 3'd2;
    localparam S_GRANT_2 = 3'd3; 

    reg [2:0] state, next_state;
    reg [7:0] outstanding_cnt; 
    reg [1:0] last_grant; // 记录上一次授权给了谁 (0, 1, 2)

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= S_IDLE;
            last_grant <= 2'd0;
        end else begin
            state <= next_state;

            if (state == S_GRANT_0) last_grant <= 2'd0;
            if (state == S_GRANT_1) last_grant <= 2'd1;
            if (state == S_GRANT_2) last_grant <= 2'd2;
        end
    end

    //： M2 的握手触发脉冲
    wire ar_fire_0 = (state == S_GRANT_0) && m0_arvalid && s_arready;
    wire r_fire_0  = (state == S_GRANT_0) && s_rvalid   && s_rlast; 
    wire ar_fire_1 = (state == S_GRANT_1) && m1_arvalid && s_arready;
    wire r_fire_1  = (state == S_GRANT_1) && s_rvalid   && s_rlast;
    wire ar_fire_2 = (state == S_GRANT_2) && m2_arvalid && s_arready; 
    wire r_fire_2  = (state == S_GRANT_2) && s_rvalid   && s_rlast;   

    // 核心计数器逻辑
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            outstanding_cnt <= 8'd0;
        end else begin
            if (state == S_GRANT_0) begin
                if (ar_fire_0 && !r_fire_0) outstanding_cnt <= outstanding_cnt + 1;
                else if (!ar_fire_0 && r_fire_0) outstanding_cnt <= outstanding_cnt - 1;
            end else if (state == S_GRANT_1) begin
                if (ar_fire_1 && !r_fire_1) outstanding_cnt <= outstanding_cnt + 1;
                else if (!ar_fire_1 && r_fire_1) outstanding_cnt <= outstanding_cnt - 1;
            end else if (state == S_GRANT_2) begin 
                if (ar_fire_2 && !r_fire_2) outstanding_cnt <= outstanding_cnt + 1;
                else if (!ar_fire_2 && r_fire_2) outstanding_cnt <= outstanding_cnt - 1;
            end else begin
                outstanding_cnt <= 8'd0;
            end
        end
    end

    // 3 通道公平轮询状态机
    always @(*) begin
        next_state = state;
        case (state)
            S_IDLE: begin
                //如果 last_grant 是 N，优先检查 N+1，然后检查 N+2...
                if (last_grant == 2'd0) begin
                    if      (m1_arvalid) next_state = S_GRANT_1;
                    else if (m2_arvalid) next_state = S_GRANT_2;
                    else if (m0_arvalid) next_state = S_GRANT_0;
                end else if (last_grant == 2'd1) begin
                    if      (m2_arvalid) next_state = S_GRANT_2;
                    else if (m0_arvalid) next_state = S_GRANT_0;
                    else if (m1_arvalid) next_state = S_GRANT_1;
                end else begin // last_grant == 2'd2
                    if      (m0_arvalid) next_state = S_GRANT_0;
                    else if (m1_arvalid) next_state = S_GRANT_1;
                    else if (m2_arvalid) next_state = S_GRANT_2;
                end
            end
            S_GRANT_0: if (outstanding_cnt == 0 && !m0_arvalid) next_state = S_IDLE;
            S_GRANT_1: if (outstanding_cnt == 0 && !m1_arvalid) next_state = S_IDLE;
            S_GRANT_2: if (outstanding_cnt == 0 && !m2_arvalid) next_state = S_IDLE;
            default: next_state = S_IDLE;
        endcase
    end

    //多路选择器 (MUX) 路由扩展
    wire is_m0 = (state == S_GRANT_0);
    wire is_m1 = (state == S_GRANT_1);
    wire is_m2 = (state == S_GRANT_2);

    // 级联三目运算符进行路由
    assign s_araddr  = is_m0 ? m0_araddr  : is_m1 ? m1_araddr  : is_m2 ? m2_araddr  : 28'd0;
    assign s_arid    = is_m0 ? m0_arid    : is_m1 ? m1_arid    : is_m2 ? m2_arid    : 4'd0;
    assign s_arlen   = is_m0 ? m0_arlen   : is_m1 ? m1_arlen   : is_m2 ? m2_arlen   : 4'd0;
    assign s_arsize  = is_m0 ? m0_arsize  : is_m1 ? m1_arsize  : is_m2 ? m2_arsize  : 3'd0;
    assign s_arburst = is_m0 ? m0_arburst : is_m1 ? m1_arburst : is_m2 ? m2_arburst : 2'd0;
    
    assign s_arvalid = is_m0 ? m0_arvalid : is_m1 ? m1_arvalid : is_m2 ? m2_arvalid : 1'b0;

    assign m0_arready = is_m0 ? s_arready : 1'b0;
    assign m1_arready = is_m1 ? s_arready : 1'b0;
    assign m2_arready = is_m2 ? s_arready : 1'b0;
    assign m0_rdata = s_rdata; assign m0_rid = s_rid; assign m0_rresp = s_rresp; assign m0_rlast = s_rlast;
    assign m0_rvalid = is_m0 ? s_rvalid : 1'b0;

    assign m1_rdata = s_rdata; assign m1_rid = s_rid; assign m1_rresp = s_rresp; assign m1_rlast = s_rlast;
    assign m1_rvalid = is_m1 ? s_rvalid : 1'b0;

    assign m2_rdata = s_rdata; assign m2_rid = s_rid; assign m2_rresp = s_rresp; assign m2_rlast = s_rlast;
    assign m2_rvalid = is_m2 ? s_rvalid : 1'b0;

    assign s_rready = is_m0 ? m0_rready : is_m1 ? m1_rready : is_m2 ? m2_rready : 1'b1;

endmodule