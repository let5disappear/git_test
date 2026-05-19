`timescale 1ns / 1ps

module warp_correct_top (
    input wire [8:0]    CROP_W,
    input wire [8:0]    CROP_H,

    input  wire         clk,         
    input  wire         rst_n,       

    input  wire         start_pulse, 
    output wire         done_flag,   
    
    // 透视变换逆矩阵 (32-bit Q15.16)
    input  wire signed [31:0] h11, h12, h13,
    input  wire signed [31:0] h21, h22, h23,
    input  wire signed [31:0] h31, h32, h33,
    // 前级 RAM 对接接口
    output wire [14:0]  ram_rd_addr,  // 外部 RAM 读地址 
    input  wire [23:0]  ram_rd_data,  // 外部 RAM 读出的 1 个 RGB888 像素

    // 后级 FIFO 写入接口
    output wire         fifo_wr_en,   
    output wire [15:0]  fifo_dst_x,    
    output wire [15:0]  fifo_dst_y,    
    output wire [23:0]  fifo_wr_data, 
    input  wire         fifo_wr_full    
);

    /*********************线网与寄存器******************/
    wire [14:0] rom_addr;
    wire [15:0] rom_data;

    wire        buf_rd_en;
    wire [15:0] buf_src_x;
    wire [15:0] buf_src_y;
    reg         buf_rd_valid;
    reg  [95:0] buf_rd_pixels;

    reg  [14:0] r_ram_rd_addr;
    assign ram_rd_addr = r_ram_rd_addr;

    /******************** 取图微型状态机******************/
    reg  [2:0]  fetch_state;
    reg  [14:0] base_y0; // 预计算当前行的基地址
    reg  [14:0] base_y1; // 预计算下一行的基地址

    localparam F_IDLE     = 3'd0;
    localparam F_PRE_CALC = 3'd1; // 预计算拍
    localparam F_REQ_11   = 3'd2; // 发送左上点地址
    localparam F_REQ_12   = 3'd3; // 发送右上点地址
    localparam F_REQ_21   = 3'd4; // 发送左下点地址，接收左上数据
    localparam F_REQ_22   = 3'd5; // 发送右下点地址，接收右上数据
    localparam F_WAIT     = 3'd6; // 接收左下数据
    localparam F_DONE     = 3'd7; // 接收右下数据，拼接完成

    // 边界保护处理
    wire [15:0] src_x_plus1 = (buf_src_x >= CROP_W-1) ? (CROP_W-1) : (buf_src_x + 1'b1);
    wire [15:0] src_y_plus1 = (buf_src_y >= CROP_H-1) ? (CROP_H-1) : (buf_src_y + 1'b1);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            fetch_state   <= F_IDLE;
            buf_rd_valid  <= 1'b0;
            r_ram_rd_addr <= 15'd0;
            buf_rd_pixels <= 96'd0;
            base_y0       <= 15'd0;
            base_y1       <= 15'd0;
        end else begin
            case (fetch_state)
                F_IDLE: begin
                    buf_rd_valid <= 1'b0;
                    if (buf_rd_en) begin
                        fetch_state <= F_PRE_CALC;
                    end
                end

                F_PRE_CALC: begin
                    // ★乘法器
                    base_y0 <= buf_src_y * CROP_W;
                    base_y1 <= src_y_plus1 * CROP_W;
                    fetch_state <= F_REQ_11;
                end

                F_REQ_11: begin
                    //请求 p11 (左上)
                    r_ram_rd_addr <= base_y0 + buf_src_x;
                    fetch_state <= F_REQ_12;
                end

                F_REQ_12: begin
                    //请求 p12 (右上)
                    r_ram_rd_addr <= base_y0 + src_x_plus1; 
                    fetch_state <= F_REQ_21;
                end

                F_REQ_21: begin
                    //请求 p21 (左下)
                    r_ram_rd_addr <= base_y1 + buf_src_x;
                    //接收 p11 (左上) -> 放入低位 [23:0]
                    buf_rd_pixels[23:0] <= ram_rd_data; 
                    fetch_state <= F_REQ_22;
                end

                F_REQ_22: begin
                    //请求 p22 (右下)
                    r_ram_rd_addr <= base_y1 + src_x_plus1;
                    //接收 p12 (右上)
                    buf_rd_pixels[47:24] <= ram_rd_data; 
                    fetch_state <= F_WAIT;
                end

                F_WAIT: begin
                    //接收 p21 (左下)
                    buf_rd_pixels[71:48] <= ram_rd_data; 
                    fetch_state <= F_DONE;
                end

                F_DONE: begin
                    //接收 p22 (右下)
                    buf_rd_pixels[95:72] <= ram_rd_data; 
                    
                    buf_rd_valid <= 1'b1;
                    fetch_state  <= F_IDLE;
                end

                default: fetch_state <= F_IDLE;
            endcase
        end
    end

    /******************** 连接核心运算模块 ******************/
    warp_correct warp_correct_inst (
        .CROP_W         (CROP_W),
        .CROP_H         (CROP_H),

        .clk            (clk),
        .rst_n          (rst_n),
        
        .start_pulse    (start_pulse),
        .done_flag      (done_flag),
        
        .h11(h11), .h12(h12), .h13(h13),
        .h21(h21), .h22(h22), .h23(h23),
        .h31(h31), .h32(h32), .h33(h33),

        .buf_rd_en      (buf_rd_en),
        .buf_src_x      (buf_src_x),
        .buf_src_y      (buf_src_y),
        .buf_rd_valid   (buf_rd_valid),
        .buf_rd_pixels  (buf_rd_pixels),

        .fifo_wr_en     (fifo_wr_en),
        .fifo_dst_x     (fifo_dst_x),
        .fifo_dst_y     (fifo_dst_y),
        .fifo_wr_data   (fifo_wr_data),
        .fifo_wr_full   (fifo_wr_full),

        .rom_addr       (rom_addr),
        .rom_data       (rom_data)
    );

    /******************** 倒数查找表 ROM 例化 ******************/
    reciprocal_rom reciprocal_rom (
      .addr(rom_addr),          
      .clk(clk),            
      .rst(~rst_n),            
      .rd_data(rom_data)     
    );

endmodule