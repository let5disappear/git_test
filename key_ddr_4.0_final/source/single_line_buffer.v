module single_line_buffer #(
    parameter DATA_WIDTH    = 8,   // 像素位宽
    parameter MAX_WIDTH = 4096     //硬件分配的最大支持图像宽度
)(
    input  wire                   clk,
    input  wire                   rst_n,
    input  wire [15:0]            img_width, // 当前实际图像宽度
    input  wire                   vld_in,    // 当前行像素有效
    input  wire [DATA_WIDTH-1:0]  din,       // 输入当前行的像素
    output wire [DATA_WIDTH-1:0]  dout       // 输出上一行同一位置的像素
);

    // 地址计数器位宽：必须满足最大支持宽度
    reg [$clog2(MAX_WIDTH)-1:0] addr_cnt;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            addr_cnt <= 0;
        end else if (vld_in) begin
            if (addr_cnt >= img_width - 1)
                addr_cnt <= 0;
            else
                addr_cnt <= addr_cnt + 1;
        end
    end

    reg [DATA_WIDTH-1:0] ram [0:MAX_WIDTH-1];

    integer i;
    initial begin
        for (i = 0; i < MAX_WIDTH; i = i + 1) begin
            ram[i] = {DATA_WIDTH{1'b0}}; // 将 RAM 初始化为全 0
        end
    end

    //先读后写
    reg [DATA_WIDTH-1:0] ram_out;
    
    initial ram_out = {DATA_WIDTH{1'b0}}; 

    always @(posedge clk) begin
        if (vld_in) begin
            ram_out <= ram[addr_cnt]; // 读出旧数据
            ram[addr_cnt] <= din;     // 写入新数据
        end
    end

    assign dout = ram_out;

endmodule