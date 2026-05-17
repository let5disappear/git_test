`timescale 1ns / 1ps

//修改
module rgb2gray (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        i_de,
    input  wire [15:0] i_rgb565,
    output reg         o_de,
    output reg  [7:0]  o_gray
);

reg [7:0] r_8b, g_8b, b_8b;
reg       de_r1;

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        r_8b  <= 8'd0; g_8b  <= 8'd0; b_8b  <= 8'd0; de_r1 <= 1'b0;
    end else begin
        de_r1 <= i_de;
        //加上低位复制提升灰度计算精度
        r_8b  <= {i_rgb565[15:11], i_rgb565[15:13]}; 
        g_8b  <= {i_rgb565[10:5],  i_rgb565[10:9]};  
        b_8b  <= {i_rgb565[4:0],   i_rgb565[4:2]};   
    end
end

reg [15:0] mult_r, mult_g, mult_b;
reg        de_r2;

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        mult_r <= 16'd0; mult_g <= 16'd0; mult_b <= 16'd0; de_r2  <= 1'b0;
    end else begin
        de_r2  <= de_r1;
        mult_r <= r_8b * 8'd77;
        mult_g <= g_8b * 8'd150;
        mult_b <= b_8b * 8'd29;
    end
end

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        o_gray <= 8'd0;
        o_de   <= 1'b0;
    end else begin
        o_de   <= de_r2;
        o_gray <= (mult_r + mult_g + mult_b) >> 8;
    end
end

endmodule