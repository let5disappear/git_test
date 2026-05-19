module win_max_11 (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       vld_in,
    input  wire [7:0] col_max,
    output wire [7:0] P_ci      // 最终的粗略亮度 P_ci
);
    // 移位寄存器，存储最近 11 个 col_max
    reg [7:0] shift_reg [0:10];
    integer i;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (i=0; i<11; i=i+1) shift_reg[i] <= 0;
        end else if (vld_in) begin
            shift_reg[0] <= col_max;
            for (i=1; i<11; i=i+1) shift_reg[i] <= shift_reg[i-1];
        end
    end

    // 再次调用上面的比较器树，找出 shift_reg[0:10] 中的最大值
    col_max_11 u_win_tree (
        .clk(clk),
        .d0(shift_reg[0]),  .d1(shift_reg[1]),  .d2(shift_reg[2]),
        .d3(shift_reg[3]),  .d4(shift_reg[4]),  .d5(shift_reg[5]),
        .d6(shift_reg[6]),  .d7(shift_reg[7]),  .d8(shift_reg[8]),
        .d9(shift_reg[9]),  .d10(shift_reg[10]),
        .max_out(P_ci)
    );
endmodule
