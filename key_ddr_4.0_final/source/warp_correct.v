`timescale 1ns / 1ps

module warp_correct #(
    parameter                       XDST = 99, // 修正后的车牌框大小 X (0~99)
    parameter                       YDST = 31  // 修正后的车牌框大小 Y (0~31)
)
(
    input wire [8:0]                CROP_W,
    input wire [8:0]                CROP_H,

    input  wire                     clk,
    input  wire                     rst_n,

    input  wire                     start_pulse, // 单拍高电平启动信号
    output reg                      done_flag,   // 整图处理完成标志
    
    //矩阵参数 (32-bit Q15.16)
    input  wire signed [31:0]       h11, h12, h13,
    input  wire signed [31:0]       h21, h22, h23,
    input  wire signed [31:0]       h31, h32, h33,

    output reg                      buf_rd_en,
    output reg  [15:0]              buf_src_x,   // 原图整数起始 X 坐标
    output reg  [15:0]              buf_src_y,   // 原图整数起始 Y 坐标
    input  wire                     buf_rd_valid,// 外部缓存数据准备好
    input  wire [95:0]              buf_rd_pixels, // 读回的 4 个RGB {p11, p10, p01, p00}

    //FIFO 写入接口
    output reg                      fifo_wr_en,
    output reg  [15:0]              fifo_dst_x,  // 目标图坐标 X
    output reg  [15:0]              fifo_dst_y,  // 目标图坐标 Y
    output reg  [23:0]              fifo_wr_data,// 算好的 1 个 RGB888 像素
    input  wire                     fifo_wr_full,// 后级 FIFO 满标志

    // 倒数查找表
    output reg  [14:0]              rom_addr,    // 15位地址线 
    input  wire [15:0]              rom_data     // 16位倒数结果 
);
    
    /****************状态机状态定义**************/
    localparam S_IDLE           = 4'd0; 
    localparam S_CALC_W_STEP1   = 4'd1; // 坐标变换：乘法拍
    localparam S_CALC_W_STEP2   = 4'd2; // 坐标变换：加法与寻址拍
    localparam S_ROM_WAIT1      = 4'd3; 
    localparam S_ROM_WAIT2      = 4'd4; 
    localparam S_MULT           = 4'd5; 
    localparam S_CALC_COORD     = 4'd6; 
    localparam S_FETCH_PIX      = 4'd7; 
    localparam S_BILINEAR_STEP1 = 4'd8; // 插值：上下行并行乘加
    localparam S_BILINEAR_STEP2 = 4'd9; // 插值：汇总相加
    localparam S_WRITE_FIFO     = 4'd10; 
    localparam S_DONE           = 4'd11; 

    /******************寄存器*******************/
    reg [3:0]                       state;
    reg [6:0]                       x_dst;
    reg [4:0]                       y_dst;

    reg [5:0]                       dx;
    reg [5:0]                       dy;

    reg [21:0]                      val_sum_R;
    reg [21:0]                      val_sum_G;
    reg [21:0]                      val_sum_B;

    reg signed [47:0]               div_num_x; 
    reg signed [47:0]               div_num_y; 
    reg signed [63:0]               mult_res_x; 
    reg signed [63:0]               mult_res_y;

    reg signed [47:0] h11_x, h12_y, h21_x, h22_y, h31_x, h32_y;
    reg [20:0] sum_R_top, sum_R_bot;
    reg [20:0] sum_G_top, sum_G_bot;
    reg [20:0] sum_B_top, sum_B_bot;

    reg [12:0] w00, w01, w10, w11;

    wire signed [47:0] w_sum = h31_x + h32_y + $signed({{16{h33[31]}}, h33});

    /*******************时序逻辑*****************/
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            done_flag  <= 1'b0;
            buf_rd_en  <= 1'b0;
            fifo_wr_en <= 1'b0;
            x_dst      <= 7'd0;
            y_dst      <= 5'd0;
            rom_addr   <= 15'd0;
            state      <= S_IDLE;
        end else begin
            case (state)
                S_IDLE: begin
                    done_flag  <= 1'b0;
                    fifo_wr_en <= 1'b0;
                    x_dst      <= 7'd0;
                    y_dst      <= 5'd0;
                    if (start_pulse) 
                        state <= S_CALC_W_STEP1;
                end

                
                S_CALC_W_STEP1: begin
                    fifo_wr_en <= 1'b0;
                    h11_x <= h11 * $signed({25'd0, x_dst});
                    h12_y <= h12 * $signed({27'd0, y_dst});
                    h21_x <= h21 * $signed({25'd0, x_dst});
                    h22_y <= h22 * $signed({27'd0, y_dst});
                    h31_x <= h31 * $signed({25'd0, x_dst});
                    h32_y <= h32 * $signed({27'd0, y_dst});
                    
                    state <= S_CALC_W_STEP2;
                end

                S_CALC_W_STEP2: begin
                    div_num_x <= h11_x + h12_y + $signed({{16{h13[31]}}, h13});
                    div_num_y <= h21_x + h22_y + $signed({{16{h23[31]}}, h23});
                    
                    // 分母 W 寻址计算
                    rom_addr  <= w_sum[16:2];
                    
                    state <= S_ROM_WAIT1;
                end

                S_ROM_WAIT1: state <= S_ROM_WAIT2;
                S_ROM_WAIT2: state <= S_MULT;

                S_MULT: begin
                    mult_res_x <= div_num_x * $signed({1'b0, rom_data});
                    mult_res_y <= div_num_y * $signed({1'b0, rom_data});
                    
                    state      <= S_CALC_COORD; 
                end

                S_CALC_COORD: begin
                    if (mult_res_x < 0) begin
                        buf_src_x <= 16'd0;
                        dx        <= 6'd0;
                    end else if (mult_res_x[39:30] >= CROP_W) begin
                        buf_src_x <= CROP_W - 1; 
                        dx        <= 6'd0;
                    end else begin
                        buf_src_x <= {6'b0, mult_res_x[39:30]};
                        dx        <= mult_res_x[29:24];
                    end
                    
                    //Y 边界钳位
                    if (mult_res_y < 0) begin
                        buf_src_y <= 16'd0;
                        dy        <= 6'd0;
                    end else if (mult_res_y[39:30] >= CROP_H) begin
                        buf_src_y <= CROP_H - 1;
                        dy        <= 6'd0;
                    end else begin
                        buf_src_y <= {6'b0, mult_res_y[39:30]};
                        dy        <= mult_res_y[29:24];
                    end

                    buf_rd_en <= 1'b1;
                    state     <= S_FETCH_PIX;
                end

                S_FETCH_PIX: begin
                    buf_rd_en <= 1'b0; //先算 4 个像素的交叉权重

                    w00 <= (7'h40 - {1'b0, dx}) * (7'h40 - {1'b0, dy});
                    w01 <= {1'b0, dx}           * (7'h40 - {1'b0, dy});
                    w10 <= (7'h40 - {1'b0, dx}) * {1'b0, dy};
                    w11 <= {1'b0, dx}           * {1'b0, dy};

                    if (buf_rd_valid) begin
                        state <= S_BILINEAR_STEP1;
                    end
                end

                // 利用权重并行乘加计算
                S_BILINEAR_STEP1: begin
                    // R 通道
                    sum_R_top <= buf_rd_pixels[23:16] * w00 + buf_rd_pixels[47:40] * w01;
                    sum_R_bot <= buf_rd_pixels[71:64] * w10 + buf_rd_pixels[95:88] * w11;
                    
                    // G 通道
                    sum_G_top <= buf_rd_pixels[15:8]  * w00 + buf_rd_pixels[39:32] * w01;
                    sum_G_bot <= buf_rd_pixels[63:56] * w10 + buf_rd_pixels[87:80] * w11;
                    
                    // B 通道
                    sum_B_top <= buf_rd_pixels[7:0]   * w00 + buf_rd_pixels[31:24] * w01;
                    sum_B_bot <= buf_rd_pixels[55:48] * w10 + buf_rd_pixels[79:72] * w11;
                    
                    state <= S_BILINEAR_STEP2;
                end

                // 插值计算流水线
                S_BILINEAR_STEP2: begin
                    val_sum_R <= sum_R_top + sum_R_bot;
                    val_sum_G <= sum_G_top + sum_G_bot;
                    val_sum_B <= sum_B_top + sum_B_bot;
                    
                    state <= S_WRITE_FIFO;
                end

                S_WRITE_FIFO: begin
                    if (!fifo_wr_full) begin                  
                        fifo_wr_data <= {val_sum_R[19:12], val_sum_G[19:12], val_sum_B[19:12]};
                        fifo_dst_x   <= {9'd0, x_dst};
                        fifo_dst_y   <= {11'd0, y_dst};
                        fifo_wr_en   <= 1'b1;
                        
                        // 2D 网格扫描
                        if (x_dst == XDST) begin
                            x_dst <= 7'd0;
                            if (y_dst == YDST) begin
                                state <= S_DONE; // 整图拉平完成
                            end else begin
                                y_dst <= y_dst + 1;
                                state <= S_CALC_W_STEP1; // 返回到新的起点
                            end
                        end else begin
                            x_dst <= x_dst + 1;
                            state <= S_CALC_W_STEP1;     // 返回到新的起点
                        end
                    end else begin
                        fifo_wr_en <= 1'b0;
                    end
                end

                S_DONE: begin
                    fifo_wr_en <= 1'b0;
                    done_flag  <= 1'b1;
                    state      <= S_IDLE;
                end

                default: state <= S_IDLE;
            endcase
        end
    end

endmodule