module fm_calc (
    input  wire        clk,
    input  wire        rst_n,
    
    //引导图像素 G_i
    input  wire [7:0]  gi_in,      

    // 11 个 Pmin
    input  wire [7:0]  pmin_0, pmin_1, pmin_2, pmin_3, pmin_4,
    input  wire [7:0]  pmin_5, pmin_6, pmin_7, pmin_8, pmin_9, pmin_10,

    // 11 个 gamma
    input  wire [14:0] gamma_0, gamma_1, gamma_2, gamma_3, gamma_4,
    input  wire [14:0] gamma_5, gamma_6, gamma_7, gamma_8, gamma_9, gamma_10,
    
    output reg  [7:0]  fm_out,

    output wire [15:0] inv_val
);

    //生成 Beta 掩码 (比较 Pmin 与 Gi)
    wire beta_0  = (pmin_0  >= gi_in);
    wire beta_1  = (pmin_1  >= gi_in);
    wire beta_2  = (pmin_2  >= gi_in);
    wire beta_3  = (pmin_3  >= gi_in);
    wire beta_4  = (pmin_4  >= gi_in);
    wire beta_5  = (pmin_5  >= gi_in);
    wire beta_6  = (pmin_6  >= gi_in);
    wire beta_7  = (pmin_7  >= gi_in);
    wire beta_8  = (pmin_8  >= gi_in);
    wire beta_9  = (pmin_9  >= gi_in);
    wire beta_10 = (pmin_10 >= gi_in);

    /*wire beta_0  = 1'b1;
    wire beta_1  = 1'b1;
    wire beta_2  = 1'b1;
    wire beta_3  = 1'b1;
    wire beta_4  = 1'b1;
    wire beta_5  = 1'b1;
    wire beta_6  = 1'b1;
    wire beta_7  = 1'b1;
    wire beta_8  = 1'b1;
    wire beta_9  = 1'b1;
    wire beta_10 = 1'b1;*/

    // 乘法与 Beta 门控阶段
    reg [22:0] p_g [0:10];
    reg [14:0] g_reg [0:10];

    always @(posedge clk) begin
        // 只有 beta 为 1，对应的分子和分母项才参与后续加法树
        p_g[0]  <= beta_0  ? ((pmin_0  * gamma_0) >>8) : 23'd0;
        p_g[1]  <= beta_1  ? ((pmin_1  * gamma_1) >>8) : 23'd0;
        p_g[2]  <= beta_2  ? ((pmin_2  * gamma_2) >>8) : 23'd0;
        p_g[3]  <= beta_3  ? ((pmin_3  * gamma_3) >>8) : 23'd0;
        p_g[4]  <= beta_4  ? ((pmin_4  * gamma_4) >>8) : 23'd0;
        p_g[5]  <= beta_5  ? ((pmin_5  * gamma_5) >>8) : 23'd0;
        p_g[6]  <= beta_6  ? ((pmin_6  * gamma_6) >>8) : 23'd0;
        p_g[7]  <= beta_7  ? ((pmin_7  * gamma_7) >>8) : 23'd0;
        p_g[8]  <= beta_8  ? ((pmin_8  * gamma_8) >>8) : 23'd0;
        p_g[9]  <= beta_9  ? ((pmin_9  * gamma_9) >>8) : 23'd0;
        p_g[10] <= beta_10 ? ((pmin_10 * gamma_10)>>8) : 23'd0;

        g_reg[0]  <= beta_0  ? gamma_0  : 15'd0;
        g_reg[1]  <= beta_1  ? gamma_1  : 15'd0;
        g_reg[2]  <= beta_2  ? gamma_2  : 15'd0;
        g_reg[3]  <= beta_3  ? gamma_3  : 15'd0;
        g_reg[4]  <= beta_4  ? gamma_4  : 15'd0;
        g_reg[5]  <= beta_5  ? gamma_5  : 15'd0;
        g_reg[6]  <= beta_6  ? gamma_6  : 15'd0;
        g_reg[7]  <= beta_7  ? gamma_7  : 15'd0;
        g_reg[8]  <= beta_8  ? gamma_8  : 15'd0;
        g_reg[9]  <= beta_9  ? gamma_9  : 15'd0;
        g_reg[10] <= beta_10 ? gamma_10 : 15'd0;
    end

    
    reg [23:0] num_l1 [0:5];
    reg [15:0] den_l1 [0:5];
    always @(posedge clk) begin
        num_l1[0] <= p_g[0] + p_g[1];
        num_l1[1] <= p_g[2] + p_g[3];
        num_l1[2] <= p_g[4] + p_g[5];
        num_l1[3] <= p_g[6] + p_g[7];
        num_l1[4] <= p_g[8] + p_g[9];
        num_l1[5] <= p_g[10];

        den_l1[0] <= g_reg[0] + g_reg[1];
        den_l1[1] <= g_reg[2] + g_reg[3];
        den_l1[2] <= g_reg[4] + g_reg[5];
        den_l1[3] <= g_reg[6] + g_reg[7];
        den_l1[4] <= g_reg[8] + g_reg[9];
        den_l1[5] <= g_reg[10];
    end

    reg [24:0] num_l2 [0:2];
    reg [16:0] den_l2 [0:2];
    always @(posedge clk) begin
        num_l2[0] <= num_l1[0] + num_l1[1];
        num_l2[1] <= num_l1[2] + num_l1[3];
        num_l2[2] <= num_l1[4] + num_l1[5];

        den_l2[0] <= den_l1[0] + den_l1[1];
        den_l2[1] <= den_l1[2] + den_l1[3];
        den_l2[2] <= den_l1[4] + den_l1[5];
    end

    reg [25:0] num_l3_0, num_l3_1;
    reg [17:0] den_l3_0, den_l3_1;
    always @(posedge clk) begin
        num_l3_0 <= num_l2[0] + num_l2[1];
        num_l3_1 <= num_l2[2];
        den_l3_0 <= den_l2[0] + den_l2[1];
        den_l3_1 <= den_l2[2];
    end

    reg [26:0] numerator;
    reg [18:0] denominator;
    always @(posedge clk) begin
        numerator   <= num_l3_0 + num_l3_1;
        denominator <= den_l3_0 + den_l3_1;
    end


        //LUT + 乘法

        wire [11:0] lut_addr = denominator[18:7];
        //wire [15:0] inv_val;
        inv_den_lut_rom u_inv (
            .clk(clk),
            .rst(~rst_n),
            .addr(lut_addr),
            .rd_data(inv_val)
        );
    
        reg [26:0] num_delay;
        always @(posedge clk)
            num_delay <= numerator;
    
        wire [42:0] fm_mult = num_delay * inv_val;
    
        always @(posedge clk) begin
            if (denominator == 0) begin
                fm_out <= gi_in;
            end else if ((fm_mult >> 15) < 8'd5)
                fm_out <= 8'd5;
            else if ((fm_mult >> 15) > 8'd255)
                fm_out <= 8'd255;
            else
                fm_out <= fm_mult[22:15]; // 提取 [22:15] 获取真实的 8 位整数像素
        end
        
endmodule