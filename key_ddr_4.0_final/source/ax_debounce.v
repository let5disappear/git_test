module ax_debounce(
    input       clk,           // 对应顶层的 cfg_clk (10MHz)
    input       rst_n,         // 对应顶层的 rstn_out
    input       button_in,     // 按键输入
    output      button_posedge // 按键按下瞬间的单脉冲 (上升沿检测)
);


    // 假设 clk 为 10MHz
    // 消除 20ms 抖动需要计数：20,000,000 / 100 = 200,000 次
    parameter COUNT_MAX = 20'd200_000; 

    reg [19:0]  count;
    reg         button_reg_d0;
    reg         button_reg_d1;
    reg         button_out_reg;
    reg         button_out_d0;

    //对输入信号进行同步，防止亚稳态，并检测信号变化
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            button_reg_d0 <= 1'b1;
            button_reg_d1 <= 1'b1;
        end else begin
            button_reg_d0 <= button_in;
            button_reg_d1 <= button_reg_d0;
        end
    end

    //计数器逻辑
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            count <= 20'd0;
            button_out_reg <= 1'b1;
        end else if (button_reg_d0 != button_reg_d1) begin
            count <= 20'd0;
        end else if (count < COUNT_MAX) begin
            count <= count + 1'b1;
        end else begin
            button_out_reg <= button_reg_d1; // 稳定后更新输出状态
        end
    end

    //边沿检测逻辑
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            button_out_d0 <= 1'b1;
        end else begin
            button_out_d0 <= button_out_reg;
        end
    end

    // 当旧状态为1，新状态为0时（按下），输出一个高脉冲
    assign button_posedge = (button_out_d0 & ~button_out_reg);

endmodule