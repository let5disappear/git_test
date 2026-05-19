`timescale 1ns / 1ps

module resize #(
    parameter TARGET_W = 320,
    parameter TARGET_H = 320  
)(
    input  wire        clk,
    input  wire        rst_n,
    input  wire        i_vsync,
    input  wire        i_hsync,
    input  wire        i_de,
    input  wire [15:0] i_data,

    output wire        o_ready,  
    input  wire        i_stall,  

    output reg         o_vsync,
    output reg         o_hsync,
    output reg         o_de,
    output reg  [15:0] o_data
);

    assign o_ready = !i_stall;
    wire valid_in = i_de && o_ready;

    // 坐标
    reg [10:0] x_cnt; // 0-1279
    reg [9:0]  y_cnt; // 0-719

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            x_cnt <= 0;
            y_cnt <= 0;
        end else if (i_vsync) begin
            x_cnt <= 0;
            y_cnt <= 0;
        end else if (valid_in) begin
            if (x_cnt == 1279) begin
                x_cnt <= 0;
                y_cnt <= y_cnt + 1;
            end else begin
                x_cnt <= x_cnt + 1;
            end
        end
    end

    wire [15:0] fixed_data = {i_data[7:0], i_data[15:8]};

    // 垂直拦截(上下截断40行)
    wire y_keep = (y_cnt >= 40 && y_cnt < 680) && (y_cnt[0] == 1'b0);

    // 水平拦截
    wire x_keep = (x_cnt[1:0] == 2'd2);


    //输出
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            o_de    <= 1'b0;
            o_data  <= 16'd0;
            o_vsync <= 1'b0;
            o_hsync <= 1'b0;
        end else if (i_vsync) begin
            o_de    <= 1'b0;
            o_data  <= 16'd0;
            o_vsync <= 1'b1;
            o_hsync <= 1'b0;
        end else begin
            o_vsync <= 1'b0;
            o_hsync <= 1'b0;
            
           
            if (valid_in && y_keep && x_keep) begin
                o_de   <= 1'b1;
                o_data <= i_data;
            end else begin
                o_de   <= 1'b0;
                
            end
        end
    end

endmodule