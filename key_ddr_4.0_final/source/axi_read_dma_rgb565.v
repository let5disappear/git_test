module axi_read_dma_rgb565 #(
    parameter AXI_ADDR_WIDTH  = 28,
    parameter AXI_DATA_WIDTH  = 256, 
    parameter BURST_LEN       = 4'd15, 
    parameter LINE_ADDR_WIDTH = 22, 
    parameter IMG_WIDTH       = 12'd1280  // 原始存入 DDR 的图像总宽度
)(
    input  wire                      axi_clk,
    input  wire                      axi_rst_n,
    input  wire                      pixel_clk,
    input  wire                      vsync,      
    input  wire                      pixel_req,  
    input  wire                      wr_frame_flag, 
    
    input  wire [11:0]               roi_x_start,
    input  wire [11:0]               roi_y_start,
    input  wire [11:0]               roi_x_end,
    input  wire [11:0]               roi_y_end,

    output wire                      vld_out,    
    output wire [7:0]                pe_r,
    output wire [7:0]                pe_g,
    output wire [7:0]                pe_b,

    output reg  [AXI_ADDR_WIDTH-1:0] axi_araddr,
    output wire [3:0]                axi_arid,
    output wire [3:0]                axi_arlen,
    output wire [2:0]                axi_arsize,
    output wire [1:0]                axi_arburst,
    output reg                       axi_arvalid,
    input  wire                      axi_arready,

    input  wire [AXI_DATA_WIDTH-1:0] axi_rdata,
    input  wire                      axi_rvalid,
    input  wire                      axi_rlast,
    input  wire [1:0]                axi_rresp,
    output wire                      axi_rready
);

    localparam ADDR_BYTES = 4; 
    localparam ADDR_PER_BURST = ((BURST_LEN + 1) * (AXI_DATA_WIDTH / 8)) / ADDR_BYTES;

    assign axi_arid    = 4'b0000;
    assign axi_arburst = 2'b01;   
    assign axi_arsize  = 3'b101;  
    assign axi_arlen   = BURST_LEN;
    assign axi_rready  = 1'b1;    

    reg vsync_d1, vsync_d2;
    always @(posedge axi_clk or negedge axi_rst_n) begin
        if (!axi_rst_n) begin
            vsync_d1 <= 1'b0;
            vsync_d2 <= 1'b0;
        end else begin
            vsync_d1 <= vsync;
            vsync_d2 <= vsync_d1;
        end
    end
    wire vsync_rising = vsync_d1 & ~vsync_d2; 

    // AXI 时钟域：在 VSYNC 上升沿锁存网络传来的动态坐标
    // 保证在这一整帧读取过程中，即使网络发来新坐标，画面也不会断层
    reg [11:0] axi_x_start, axi_y_start, axi_x_end, axi_y_end;
    always @(posedge axi_clk or negedge axi_rst_n) begin
        if (!axi_rst_n) begin
            axi_x_start <= 12'd0;
            axi_y_start <= 12'd0;
            axi_x_end   <= IMG_WIDTH;
            axi_y_end   <= 12'd720;
        end else if (vsync_rising) begin
            axi_x_start <= roi_x_start;
            axi_y_start <= roi_y_start;
            axi_x_end   <= roi_x_end;
            axi_y_end   <= roi_y_end;
        end
    end

    // 动态计算 AXI 地址步进与参数
    wire [11:0] aligned_x_start = axi_x_start & ~12'h00F; 
    wire [3:0]  pixel_skip_start = axi_x_start[3:0];      
    wire [11:0] roi_width = axi_x_end - axi_x_start;          
    
    wire [12:0] total_pixels_needed = pixel_skip_start + roi_width; 
    wire [11:0] bursts_per_row = (total_pixels_needed + 13'd255) >> 8; 

    wire [27:0] aligned_start_offset = ((axi_y_start * IMG_WIDTH + aligned_x_start) * 2) / ADDR_BYTES;
    wire [27:0] orig_line_addr_stride = (IMG_WIDTH * 2) / ADDR_BYTES;

    wire [27:0] dynamic_base_addr = (~wr_frame_flag) ? (28'b1 << LINE_ADDR_WIDTH) : 28'd0;

    // 状态机与计数器
    reg [11:0]  burst_cnt; 
    reg [11:0]  row_cnt;      
    reg         roi_done;     

    wire        fifo_prog_full; 
    wire        fifo_empty;
    wire [15:0] fifo_rdata_16bit;

    localparam E_IDLE = 3'd0; 
    localparam E_RD   = 3'd1; 
    localparam E_END  = 3'd2; 
    reg [2:0] rd_state;
    
    wire read_req = ~fifo_prog_full & ~vsync_d2 & ~roi_done; 

    always @(posedge axi_clk or negedge axi_rst_n) begin
        if (!axi_rst_n) begin
            rd_state    <= E_IDLE;
            axi_arvalid <= 1'b0;
        end else begin
            case (rd_state)
                E_IDLE: begin
                    if (read_req) begin
                        axi_arvalid <= 1'b1;
                        rd_state    <= E_RD; 
                    end
                end
                E_RD: begin
                    if (axi_arvalid & axi_arready) begin
                        axi_arvalid <= 1'b0;
                        rd_state    <= E_END; 
                    end
                end
                E_END: begin
                    if (axi_rvalid & axi_rready & axi_rlast) begin
                        rd_state <= E_IDLE;
                    end
                end
                default: rd_state <= E_IDLE; 
            endcase
        end
    end

    // 基于 burst 计数的 AXI 地址跳转
    always @(posedge axi_clk or negedge axi_rst_n) begin
        if (!axi_rst_n) begin
            axi_araddr <= 28'd0;
            burst_cnt  <= 12'd0;
            row_cnt    <= 12'd0;
            roi_done   <= 1'b0;
        end else if (vsync_rising) begin
            axi_araddr <= dynamic_base_addr + aligned_start_offset;
            burst_cnt  <= 12'd0;
            row_cnt    <= 12'd0;
            roi_done   <= 1'b0;
        end else if (axi_arvalid & axi_arready) begin
            if (burst_cnt + 1 >= bursts_per_row) begin
                burst_cnt <= 12'd0;
                
                if (row_cnt + 1 >= (axi_y_end - axi_y_start)) begin
                    roi_done <= 1'b1;
                end else begin
                    row_cnt    <= row_cnt + 1'b1;
                    axi_araddr <= dynamic_base_addr + aligned_start_offset + (row_cnt + 1) * orig_line_addr_stride;
                end
            end else begin
                burst_cnt  <= burst_cnt + 1'b1;
                axi_araddr <= axi_araddr + ADDR_PER_BURST;
            end
        end
    end

    pds_async_fifo_256to16 u_async_fifo (
        .wr_clk        (axi_clk),
        .wr_rst        (~axi_rst_n | vsync_d2), 
        .wr_en         (axi_rvalid & ~vsync_d2), 
        .wr_data       (axi_rdata),
        .almost_full   (fifo_prog_full), 
        .wr_full       (),
        
        .rd_clk        (pixel_clk),
        .rd_rst        (~axi_rst_n | vsync), 
        .rd_en         (fifo_rd_en), 
        .rd_data       (fifo_rdata_16bit),
        .rd_empty      (),
        .almost_empty  (fifo_empty)
    );

    wire [4:0] r_5 = fifo_rdata_16bit[15:11];
    wire [5:0] g_6 = fifo_rdata_16bit[10:5];
    wire [4:0] b_5 = fifo_rdata_16bit[4:0];

    assign pe_r = {r_5, r_5[4:2]};
    assign pe_g = {g_6, g_6[5:4]};
    assign pe_b = {b_5, b_5[4:2]};


    //Pixel 时钟域：锁存参数，解决跨时钟域读取偏移问题

    reg [3:0]  pix_pixel_skip_start;
    reg [11:0] pix_roi_width;
    reg [12:0] pix_pixels_per_row_padded;

    always @(posedge pixel_clk or negedge axi_rst_n) begin
        if (!axi_rst_n) begin
            pix_pixel_skip_start <= 4'd0;
            pix_roi_width <= 12'd0;
            pix_pixels_per_row_padded <= 13'd0;
        end else if (vsync) begin 
            pix_pixel_skip_start <= roi_x_start[3:0];
            pix_roi_width <= roi_x_end - roi_x_start;
            // 补偿字节对齐后的实际读取像素数量
            pix_pixels_per_row_padded <= (((roi_x_start[3:0] + (roi_x_end - roi_x_start)) + 13'd255) >> 8) << 8;
        end
    end

    reg [12:0] p_h_cnt;
    reg        vld_out_reg;

    wire is_valid_data = (p_h_cnt >= pix_pixel_skip_start) && (p_h_cnt < pix_pixel_skip_start + pix_roi_width);
    wire pop_req       = is_valid_data ? pixel_req : 1'b1; 
    wire fifo_rd_en    = ~fifo_empty & pop_req;

    always @(posedge pixel_clk or negedge axi_rst_n) begin
        if (!axi_rst_n) begin
            p_h_cnt     <= 13'd0;
            vld_out_reg <= 1'b0;
        end else if (vsync) begin 
            p_h_cnt     <= 13'd0;
            vld_out_reg <= 1'b0;
        end else begin
            vld_out_reg <= is_valid_data & fifo_rd_en; 

            if (fifo_rd_en) begin
                if (p_h_cnt == pix_pixels_per_row_padded - 1)
                    p_h_cnt <= 13'd0;
                else
                    p_h_cnt <= p_h_cnt + 1'b1;
            end
        end
    end
    assign vld_out = vld_out_reg;

endmodule