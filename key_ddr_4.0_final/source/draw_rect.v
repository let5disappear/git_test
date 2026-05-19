`timescale 1ns / 1ps

module draw_rect #(
    parameter BORDER_WIDTH = 4'd4,     // 矩形线框的粗细（像素数）
    parameter RECT_COLOR   = 16'hF800   // 边框颜色
)(
    input  wire        clk,             // 像素时钟 (pix_clk 74.25MHz)
    input  wire        rst_n,           // 复位信号

    // 给定的两个对角像素坐标
    input  wire [11:0] point1_x,
    input  wire [11:0] point1_y,
    input  wire [11:0] point2_x,
    input  wire [11:0] point2_y,

    // 输入视频流
    input  wire        in_vs,
    input  wire        in_hs,
    input  wire        in_de,
    input  wire [15:0] in_data,

    // 输出视频流
    output reg         out_vs,
    output reg         out_hs,
    output reg         out_de,
    output reg  [15:0] out_data
);

    //获取矩形的左上角和右下角坐标
    wire [11:0] x_min = (point1_x < point2_x) ? point1_x : point2_x;
    wire [11:0] x_max = (point1_x < point2_x) ? point2_x : point1_x;
    wire [11:0] y_min = (point1_y < point2_y) ? point1_y : point2_y;
    wire [11:0] y_max = (point1_y < point2_y) ? point2_y : point1_y;

    
    reg [11:0] x_cnt;
    reg [11:0] y_cnt;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            x_cnt <= 12'd0;
            y_cnt <= 12'd0;
        end else if (in_vs) begin 
            // 场同步信号到来，坐标清零
            x_cnt <= 12'd0;
            y_cnt <= 12'd0;
        end else if (in_de) begin
            // 数据有效时，X坐标累加
            x_cnt <= x_cnt + 12'd1;
        end else if (x_cnt > 0) begin
            // 数据无效且 X > 0，X清零，Y坐标累加
            x_cnt <= 12'd0;
            y_cnt <= y_cnt + 12'd1;
        end
    end

    //判断当前扫描的像素是否在矩形线框上
    wire is_in_box_x = (x_cnt >= x_min) && (x_cnt <= x_max);
    wire is_in_box_y = (y_cnt >= y_min) && (y_cnt <= y_max);

    // 判断是否落在边线上
    wire is_border_x = (x_cnt >= x_min && x_cnt < x_min + BORDER_WIDTH) || 
                       (x_cnt <= x_max && x_cnt > x_max - BORDER_WIDTH);
    wire is_border_y = (y_cnt >= y_min && y_cnt < y_min + BORDER_WIDTH) || 
                       (y_cnt <= y_max && y_cnt > y_max - BORDER_WIDTH);

    // 只有在矩形区域内，并且在边框宽度范围内，才画线
    wire draw_rect_en = is_in_box_x && is_in_box_y && (is_border_x || is_border_y);

    //将视频信号打一拍输出，并完成颜色替换
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            out_vs   <= 1'b0;
            out_hs   <= 1'b0;
            out_de   <= 1'b0;
            out_data <= 16'd0;
        end else begin
            out_vs   <= in_vs;
            out_hs   <= in_hs;
            out_de   <= in_de;
            
            if (in_de && draw_rect_en) begin
                out_data <= RECT_COLOR; // 如果在边框上，强制替换为边框颜色
            end else begin
                out_data <= in_data;    // 否则透传原本的画面
            end
        end
    end

endmodule