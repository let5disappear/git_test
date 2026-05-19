`timescale 1ns / 1ps

module retinex_top #(
    parameter DATA_WIDTH = 8,
    parameter IMG_WIDTH  = 300 
)(
    input  wire clk,
    input  wire rst_n,
    
    input  wire [15:0] img_width,  
    input  wire [15:0] img_height, 
    
    input  wire vld_in,

    input  wire [7:0] p_r,
    input  wire [7:0] p_g,
    input  wire [7:0] p_b,
    
    output wire vld_out,
    output wire [7:0] pe_r,
    output wire [7:0] pe_g,
    output wire [7:0] pe_b,

    input  wire frame_sync
);


    localparam LAT_COL_MAX = 4; // col_max_11 固有延迟
    localparam LAT_WIN_MAX = 1; // win_max_11 固有延迟
    localparam LAT_COL_MIN = 4; // col_min_11 固有延迟
    localparam LAT_FM      = 6; // fm_calc 固有延迟
    localparam LAT_REMAP   = 14;// remapping_calc 固有延迟

    localparam ALIGN_PCI   = LAT_COL_MAX;                               // = 4
    localparam ALIGN_PMIN  = LAT_COL_MAX + LAT_WIN_MAX + LAT_COL_MIN;   // = 9
    localparam ALIGN_FM    = ALIGN_PMIN + LAT_FM;                       // = 15
    localparam ALIGN_TOTAL = ALIGN_FM + LAT_REMAP;                      // = 29

    // 流水线自动排空
    wire [31:0] spatial_delay = ({16'd0, img_width} << 3) + ({16'd0, img_width} << 1) + 10;
    
    //排空目标必须加上计算流水线的 29 拍，把卡住的像素顶出来
    wire [31:0] flush_target = spatial_delay + 40; 
    
    wire [31:0] align_target = spatial_delay;

    reg [15:0] col_cnt;
    reg [15:0] row_cnt;
    reg [31:0] flush_cnt;
    reg        flush_en;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            col_cnt <= 0; row_cnt <= 0; flush_cnt <= 0; flush_en <= 0;
        end else if (frame_sync) begin
            col_cnt <= 0; row_cnt <= 0; flush_cnt <= 0; flush_en <= 0;
        end else if (vld_in) begin
            if (col_cnt == img_width - 1) begin
                col_cnt <= 0;
                if (row_cnt == img_height - 1) begin
                    row_cnt <= 0;
                    flush_en <= 1;
                end else begin
                    row_cnt <= row_cnt + 1;
                end
            end else begin
                col_cnt <= col_cnt + 1;
            end
        end else if (flush_en) begin
            if (flush_cnt < flush_target) begin
                flush_cnt <= flush_cnt + 1;
            end else begin
                flush_en  <= 0;  
                flush_cnt <= 0;
            end
        end
    end

    wire internal_vld = vld_in | flush_en;

    reg [7:0] p_r_latch, p_g_latch, p_b_latch;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            p_r_latch <= 0; p_g_latch <= 0; p_b_latch <= 0;
        end else if (vld_in) begin
            p_r_latch <= p_r; p_g_latch <= p_g; p_b_latch <= p_b;
        end
    end

    wire [7:0] p_r_int = vld_in ? p_r : p_r_latch;
    wire [7:0] p_g_int = vld_in ? p_g : p_g_latch;
    wire [7:0] p_b_int = vld_in ? p_b : p_b_latch;

    // 1. 计算 Gi
    reg [7:0] gi;
    always @(posedge clk) begin
        gi <= (p_r_int > p_g_int) ? ((p_r_int > p_b_int) ? p_r_int : p_b_int) : ((p_g_int > p_b_int) ? p_g_int : p_b_int);
    end

    // 2. Gi Linebuffer
    wire [7:0] gi_line [0:10];
    assign gi_line[0] = gi;

    genvar i;
    generate
        for (i=0; i<10; i=i+1) begin: GI_LINEBUF
            single_line_buffer #(.DATA_WIDTH(8), .MAX_WIDTH(IMG_WIDTH)) u_linebuf (
                .clk(clk), .rst_n(rst_n), .img_width(img_width),
                .vld_in(internal_vld), .din(gi_line[i]), .dout(gi_line[i+1])
            );
        end
    endgenerate

    // 延迟链
    reg [31:0] dly_en_pipe; 
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) dly_en_pipe <= 0;
        else dly_en_pipe <= {dly_en_pipe[30:0], internal_vld};
    end

    //列最大
    wire [7:0] col_max_out;
    col_max_11 u_col_max (
        .clk(clk),
        .d0(gi_line[0]), .d1(gi_line[1]), .d2(gi_line[2]), .d3(gi_line[3]),
        .d4(gi_line[4]), .d5(gi_line[5]), .d6(gi_line[6]), .d7(gi_line[7]),
        .d8(gi_line[8]), .d9(gi_line[9]), .d10(gi_line[10]),
        .max_out(col_max_out)
    );

    //行最大 (对齐 ALIGN_PCI)
    wire [7:0] pci;
    win_max_11 u_win_max (
        .clk(clk), .rst_n(rst_n),
        .vld_in(dly_en_pipe[ALIGN_PCI]), 
        .col_max(col_max_out),
        .P_ci(pci)
    );

    //Pci Linebuffer
    wire [7:0] pci_line [0:10];
    assign pci_line[0] = pci;
    generate
        for (i=0; i<10; i=i+1) begin: PCI_LINEBUF
            single_line_buffer #(.DATA_WIDTH(8), .MAX_WIDTH(IMG_WIDTH)) u_linebuf (
                .clk(clk), .rst_n(rst_n), .img_width(img_width),        
                .vld_in(dly_en_pipe[ALIGN_PCI + LAT_WIN_MAX]), //  修复错位
                .din(pci_line[i]), .dout(pci_line[i+1])
            );
        end
    endgenerate

    //列最小
    wire [7:0] col_min_out;
    col_min_11 u_col_min (
        .clk(clk),
        .d0(pci_line[0]), .d1(pci_line[1]), .d2(pci_line[2]), .d3(pci_line[3]),
        .d4(pci_line[4]), .d5(pci_line[5]), .d6(pci_line[6]), .d7(pci_line[7]),
        .d8(pci_line[8]), .d9(pci_line[9]), .d10(pci_line[10]),
        .min_out(col_min_out)
    );

    //横向 shift
    reg [7:0] pmin_shift[0:10];
    integer j;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (j=0; j<11; j=j+1) pmin_shift[j] <= 0;
        end else if (dly_en_pipe[ALIGN_PMIN]) begin  
            pmin_shift[0] <= col_min_out;
            for (j=1; j<11; j=j+1) pmin_shift[j] <= pmin_shift[j-1];
        end
    end

    //提取中心 gi_center
    reg [7:0] gi_spat [0:9];
    integer c1;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (c1=0; c1<10; c1=c1+1) gi_spat[c1] <= 0;
        end else if (internal_vld) begin 
            gi_spat[0] <= gi_line[10]; 
            for (c1=1; c1<10; c1=c1+1) gi_spat[c1] <= gi_spat[c1-1];
        end
    end

    reg [7:0] gi_pipe [0:ALIGN_PMIN];
    integer c2;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (c2=0; c2<=ALIGN_PMIN; c2=c2+1) gi_pipe[c2] <= 0;
        end else begin 
            gi_pipe[0] <= gi_spat[9];
            for (c2=1; c2<=ALIGN_PMIN; c2=c2+1) gi_pipe[c2] <= gi_pipe[c2-1];
        end
    end
    wire [7:0] gi_center = gi_pipe[ALIGN_PMIN];

    wire [14:0] gamma [0:10];
    generate
        for (i=0; i<11; i=i+1) begin: GAMMA_GEN
            wire [7:0] diff;
            assign diff = (pmin_shift[i] > gi_center) ? (pmin_shift[i] - gi_center) : (gi_center - pmin_shift[i]);
            gamma_calc u_gamma (.diff(diff), .gamma_fixed(gamma[i]));
        end
    endgenerate

    //Fm 计算
    wire [15:0] inv_val; 
    wire [7:0] fm;
    fm_calc u_fm (
        .clk(clk), .rst_n(rst_n), .gi_in(gi_center), 
        .pmin_0(pmin_shift[0]), .pmin_1(pmin_shift[1]), .pmin_2(pmin_shift[2]), .pmin_3(pmin_shift[3]),
        .pmin_4(pmin_shift[4]), .pmin_5(pmin_shift[5]), .pmin_6(pmin_shift[6]), .pmin_7(pmin_shift[7]),
        .pmin_8(pmin_shift[8]), .pmin_9(pmin_shift[9]), .pmin_10(pmin_shift[10]),
        .gamma_0(gamma[0]), .gamma_1(gamma[1]), .gamma_2(gamma[2]), .gamma_3(gamma[3]),
        .gamma_4(gamma[4]), .gamma_5(gamma[5]), .gamma_6(gamma[6]), .gamma_7(gamma[7]),
        .gamma_8(gamma[8]), .gamma_9(gamma[9]), .gamma_10(gamma[10]),
        .fm_out(fm), .inv_val(inv_val)
    );

    //RGB原图 对齐 
    wire [23:0] rgb_line [0:10];
    assign rgb_line[0] = {p_r_int, p_g_int, p_b_int}; 

    generate
        for (i=0; i<10; i=i+1) begin: RGB_LINEBUF
            single_line_buffer #(.DATA_WIDTH(24), .MAX_WIDTH(IMG_WIDTH)) u_rgb_linebuf (
                .clk(clk), .rst_n(rst_n), .img_width(img_width),       
                .vld_in(internal_vld), .din(rgb_line[i]), .dout(rgb_line[i+1])
            );
        end
    endgenerate

    reg [23:0] rgb_spat [0:9];
    integer k1;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (k1=0; k1<10; k1=k1+1) rgb_spat[k1] <= 24'd0;
        end else if (internal_vld) begin
            rgb_spat[0] <= rgb_line[10];
            for (k1=1; k1<10; k1=k1+1) rgb_spat[k1] <= rgb_spat[k1-1];
        end
    end

    reg [23:0] rgb_pipe [0:ALIGN_FM];
    integer k2;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (k2=0; k2<=ALIGN_FM; k2=k2+1) rgb_pipe[k2] <= 24'd0;
        end else begin 
            rgb_pipe[0] <= rgb_spat[9];
            for (k2=1; k2<=ALIGN_FM; k2=k2+1) rgb_pipe[k2] <= rgb_pipe[k2-1];
        end
    end

    wire [7:0] pr_aligned = rgb_pipe[ALIGN_FM][23:16];
    wire [7:0] pg_aligned = rgb_pipe[ALIGN_FM][15:8];
    wire [7:0] pb_aligned = rgb_pipe[ALIGN_FM][7:0];


    // VLD_OUT 生成
    reg [31:0] valid_pixel_cnt;
    reg        vld_spat_out;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            valid_pixel_cnt <= 0;
            vld_spat_out    <= 0;
        end else if (frame_sync) begin
            valid_pixel_cnt <= 0;
            vld_spat_out    <= 0;
        end else if (internal_vld) begin 
            if (valid_pixel_cnt < align_target) begin
                valid_pixel_cnt <= valid_pixel_cnt + 1;
                vld_spat_out    <= 0;
            end else begin
                vld_spat_out    <= 1; 
            end
        end else begin
            vld_spat_out <= 0;
        end
    end

    // 纯移位打拍
    reg [ALIGN_TOTAL:0] vld_out_pipe;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            vld_out_pipe <= 0;
        end else begin
            vld_out_pipe <= {vld_out_pipe[ALIGN_TOTAL-1:0], vld_spat_out};
        end
    end

    assign vld_out = vld_out_pipe[ALIGN_TOTAL];

    remapping_calc u_remap (
        .clk(clk), .rst_n(rst_n),
        .p_r_delayed(pr_aligned), .p_g_delayed(pg_aligned), .p_b_delayed(pb_aligned),
        .fm_in(fm),
        .pe_r(pe_r), .pe_g(pe_g), .pe_b(pe_b)
    );

endmodule