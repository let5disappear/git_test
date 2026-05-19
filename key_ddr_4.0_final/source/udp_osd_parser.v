`timescale 1ns / 1ps

module udp_osd_parser (
    //以太网时钟域 (125MHz)
    input  wire        udp_clk,
    input  wire        rst_n,
    input  wire        udp_valid,
    input  wire [7:0]  udp_data,

    //像素时钟域 (74.25MHz)
    input  wire        pix_clk,
    
    // [0x02指令输出]: 8个字符
    output reg  [7:0]  char0, char1, char2, char3, char4, char5, char6, char7,
    
    // [0x01指令输出]: 4个坐标 (16-bit)
    output reg  [15:0] box_x1, box_y1, box_x2, box_y2,
    
    // [0x01指令输出]: 3x3 有符号矩阵
    output reg signed [31:0] mat_00, mat_01, mat_02,
    output reg signed [31:0] mat_10, mat_11, mat_12,
    output reg signed [31:0] mat_20, mat_21, mat_22
);


    //动态路由接收状态机 (以太网时钟域)

    reg [5:0]  byte_cnt;        // 计数器
    reg [5:0]  target_len;      // 当前指令包的目标总长度
    reg [7:0]  rx_buf [1:44];   // 数据载荷缓存区 (最大 44 字节)
    
    // 两路独立的更新请求翻转信号
    reg update_t1_req; //坐标矩阵更新
    reg update_t2_req; //字符更新

    always @(posedge udp_clk or negedge rst_n) begin
        if (!rst_n) begin
            byte_cnt      <= 0;
            target_len    <= 0;
            update_t1_req <= 1'b0;
            update_t2_req <= 1'b0;
        end else begin
            if (udp_valid) begin
                if (byte_cnt == 0) begin
                    //帧头路由
                    if (udp_data == 8'h01) begin
                        target_len <= 6'd45; // 0x01 指令包总长 45
                        byte_cnt   <= 1;
                    end else if (udp_data == 8'h02) begin
                        target_len <= 6'd9;  // 0x02 指令包总长 9
                        byte_cnt   <= 1;
                    end
                end 
                else if (byte_cnt < target_len) begin
                    
                    rx_buf[byte_cnt] <= udp_data;
                    
                    if (byte_cnt == target_len - 1) begin
                        // 接收到最后一个字节，触发对应类型的更新
                        if (target_len == 6'd45) update_t1_req <= ~update_t1_req;
                        if (target_len == 6'd9)  update_t2_req <= ~update_t2_req;
                        
                        
                        byte_cnt <= 6'd60; 
                    end else begin
                        byte_cnt <= byte_cnt + 1;
                    end
                end
                
            end else begin
                //清理计数器准备接下一包
                byte_cnt <= 0;
            end
        end
    end


    // 2双通道跨时钟域处理数据重组

    reg t1_d1, t1_d2, t1_d3;
    reg t2_d1, t2_d2, t2_d3;
    
    always @(posedge pix_clk or negedge rst_n) begin
        if (!rst_n) begin
            t1_d1 <= 0; t1_d2 <= 0; t1_d3 <= 0;
            t2_d1 <= 0; t2_d2 <= 0; t2_d3 <= 0;
            
            {char0, char1, char2, char3, char4, char5, char6, char7} <= 0;
            {box_x1, box_y1, box_x2, box_y2} <= 0;
            {mat_00, mat_01, mat_02, mat_10, mat_11, mat_12, mat_20, mat_21, mat_22} <= 0;
        end else begin
            // 同步 Type 1 信号
            t1_d1 <= update_t1_req; t1_d2 <= t1_d1; t1_d3 <= t1_d2;
            // 同步 Type 2 信号
            t2_d1 <= update_t2_req; t2_d2 <= t2_d1; t2_d3 <= t2_d2;
            

            // 通道 1: 检测到 0x01 指令更新 (坐标与矩阵)

            if (t1_d2 != t1_d3) begin
                // 16-bit 坐标拼接 (大端模式)
                box_x1 <= {rx_buf[1], rx_buf[2]};
                box_y1 <= {rx_buf[3], rx_buf[4]};
                box_x2 <= {rx_buf[5], rx_buf[6]};
                box_y2 <= {rx_buf[7], rx_buf[8]};

                // 32-bit 矩阵拼接 (大端模式)
                mat_00 <= {rx_buf[9],  rx_buf[10], rx_buf[11], rx_buf[12]};
                mat_01 <= {rx_buf[13], rx_buf[14], rx_buf[15], rx_buf[16]};
                mat_02 <= {rx_buf[17], rx_buf[18], rx_buf[19], rx_buf[20]};
                mat_10 <= {rx_buf[21], rx_buf[22], rx_buf[23], rx_buf[24]};
                mat_11 <= {rx_buf[25], rx_buf[26], rx_buf[27], rx_buf[28]};
                mat_12 <= {rx_buf[29], rx_buf[30], rx_buf[31], rx_buf[32]};
                mat_20 <= {rx_buf[33], rx_buf[34], rx_buf[35], rx_buf[36]};
                mat_21 <= {rx_buf[37], rx_buf[38], rx_buf[39], rx_buf[40]};
                mat_22 <= {rx_buf[41], rx_buf[42], rx_buf[43], rx_buf[44]};
            end


            // 通道 2: 检测到 0x02 指令更新 (字符)

            if (t2_d2 != t2_d3) begin
                char0 <= rx_buf[1]; char1 <= rx_buf[2]; char2 <= rx_buf[3];
                char3 <= rx_buf[4]; char4 <= rx_buf[5]; char5 <= rx_buf[6];
                char6 <= rx_buf[7]; char7 <= rx_buf[8];
            end
        end
    end
endmodule