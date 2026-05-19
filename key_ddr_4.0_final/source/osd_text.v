`timescale 1ns / 1ps

module osd_text #(
    parameter TEXT_COLOR = 16'hFFE0  
)(
    input  wire        clk,
    input  wire        rst_n,

    // 车牌边框的左上角坐标
    input  wire [11:0] box_x1,
    input  wire [11:0] box_y1,

    // 车牌字符索引
    input  wire [7:0] char0_idx, input  wire [7:0] char1_idx,
    input  wire [7:0] char2_idx, input  wire [7:0] char3_idx,
    input  wire [7:0] char4_idx, input  wire [7:0] char5_idx,
    input  wire [7:0] char6_idx, input  wire [7:0] char7_idx,

    // 原始视频流输入
    input  wire        in_vs,
    input  wire        in_hs,
    input  wire        in_de,
    input  wire [15:0] in_data,

    // 叠加字符后的视频流输出
    output reg         out_vs,
    output reg         out_hs,
    output reg         out_de,
    output reg  [15:0] out_data
);

    //坐标生成 (无变化，极其稳定)
    reg [11:0] x_cnt, y_cnt;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            x_cnt <= 0; y_cnt <= 0;
        end else if (in_vs) begin
            x_cnt <= 0; y_cnt <= 0;
        end else if (in_de) begin
            x_cnt <= x_cnt + 1;
        end else if (x_cnt > 0) begin
            x_cnt <= 0; y_cnt <= y_cnt + 1;
        end
    end

    //确定文字显示区域 (开启 2 倍放大后，宽和高翻倍为 32x32)
    wire [11:0] text_start_x = box_x1;
    wire [11:0] text_start_y = (box_y1 > 35) ? (box_y1 - 35) : 0; 
    wire [11:0] text_end_x   = text_start_x + 12'd256; // 8个字符 * 32宽 = 256
    wire [11:0] text_end_y   = text_start_y + 12'd32;  // 32高

    wire is_in_text_area = (x_cnt >= text_start_x) && (x_cnt < text_end_x) &&
                           (y_cnt >= text_start_y) && (y_cnt < text_end_y);


    // 相减算出相对于框左上角的偏移，然后直接向右移 1 位，实现像素点长宽各放大 2 倍
    wire [11:0] dx_scaled = (x_cnt - text_start_x) >> 1; 
    wire [11:0] dy_scaled = (y_cnt - text_start_y) >> 1; 

    // 使用位提取直接获得目标，[6:4] 等效于除以 16，[3:0] 等效于对 16 取余
    wire [2:0] current_char_num = dx_scaled[6:4]; 
    wire [3:0] char_x_offset    = dx_scaled[3:0]; 
    wire [3:0] char_y_offset    = dy_scaled[3:0]; 

    //查表索引选择
    reg [7:0] current_char_idx;
    always @(*) begin
        case(current_char_num)
            3'd0: current_char_idx = char0_idx;
            3'd1: current_char_idx = char1_idx;
            3'd2: current_char_idx = char2_idx;
            3'd3: current_char_idx = char3_idx;
            3'd4: current_char_idx = char4_idx;
            3'd5: current_char_idx = char5_idx;
            3'd6: current_char_idx = char6_idx;
            3'd7: current_char_idx = char7_idx;
            default: current_char_idx = 8'hFF;
        endcase
    end
    wire is_blank_char = (current_char_idx == 8'hFF);

    // 乘 16 等效于左移 4 位，直接拼接即可，完美且零延迟
    wire [10:0] rom_addr = {current_char_idx[6:0], char_y_offset};
    wire [15:0] rom_data;

    // 例化 ROM IP
    font_rom u_font_rom (
      .addr    ( rom_addr ),
      .clk     ( clk      ),
      .rst     ( ~rst_n   ),
      .rd_data ( rom_data )
    );

    // 6. 流水线打拍对齐 (等待 ROM 的 1 周期读取延迟)
    reg        in_vs_d1, in_hs_d1, in_de_d1;
    reg [15:0] in_data_d1;
    reg        is_in_text_area_d1;
    reg [3:0]  char_x_offset_d1;
    reg is_blank_char_d1;

    always @(posedge clk) begin
        in_vs_d1           <= in_vs;
        in_hs_d1           <= in_hs;
        in_de_d1           <= in_de;
        in_data_d1         <= in_data;
        is_in_text_area_d1 <= is_in_text_area;
        char_x_offset_d1   <= char_x_offset;
        is_blank_char_d1   <= is_blank_char;
    end

    // 7. 像素输出合成
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            out_vs <= 0; out_hs <= 0; out_de <= 0; out_data <= 0;
        end else begin
            out_vs <= in_vs_d1;
            out_hs <= in_hs_d1;
            out_de <= in_de_d1;
            
            if (in_de_d1) begin
                // 使用极其精妙的 ~char_x_offset_d1 等效于 (15 - offset)
                if (is_in_text_area_d1 && rom_data[ ~char_x_offset_d1 ]&&!is_blank_char_d1) begin
                    out_data <= TEXT_COLOR; // 命中字模点阵，输出黄色
                end else begin
                    out_data <= in_data_d1; // 未命中，透传原本背景
                end
            end else begin
                out_data <= 16'd0;
            end
        end
    end

endmodule