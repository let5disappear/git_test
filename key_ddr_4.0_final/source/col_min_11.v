module col_min_11 (
    input  wire       clk,
    input  wire [7:0] d0, d1, d2, d3, d4, d5, d6, d7, d8, d9, d10,
    output reg  [7:0] min_out
);
    // 第一级流水：11 -> 6
    reg [7:0] stg1_m0, stg1_m1, stg1_m2, stg1_m3, stg1_m4, stg1_m5;
    always @(posedge clk) begin
        stg1_m0 <= (d0 < d1) ? d0 : d1;
        stg1_m1 <= (d2 < d3) ? d2 : d3;
        stg1_m2 <= (d4 < d5) ? d4 : d5;
        stg1_m3 <= (d6 < d7) ? d6 : d7;
        stg1_m4 <= (d8 < d9) ? d8 : d9;
        stg1_m5 <= d10; 
    end

    // 第二级流水：6 -> 3
    reg [7:0] stg2_m0, stg2_m1, stg2_m2;
    always @(posedge clk) begin
        stg2_m0 <= (stg1_m0 < stg1_m1) ? stg1_m0 : stg1_m1;
        stg2_m1 <= (stg1_m2 < stg1_m3) ? stg1_m2 : stg1_m3;
        stg2_m2 <= (stg1_m4 < stg1_m5) ? stg1_m4 : stg1_m5;
    end

    // 第三级流水：3 -> 2
    reg [7:0] stg3_m0, stg3_m1;
    always @(posedge clk) begin
        stg3_m0 <= (stg2_m0 < stg2_m1) ? stg2_m0 : stg2_m1;
        stg3_m1 <= stg2_m2;
    end

    // 第四级流水：2 -> 1
    always @(posedge clk) begin
        min_out <= (stg3_m0 < stg3_m1) ? stg3_m0 : stg3_m1;
    end
endmodule
