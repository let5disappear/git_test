`timescale 1ns / 1ps
module udp_axi_reader #(
    parameter START_ADDR = 28'h000_0000,
    parameter END_ADDR   = 28'd460800 // 1280*720 / 2
)(
    input  wire         core_clk,
    input  wire         rst_n,
    input  wire         send_trigger, 

    output reg  [27:0]  axi_araddr,
    output wire [3:0]   axi_arid,
    output reg  [3:0]   axi_arlen,
    output reg          axi_arvalid,
    input  wire         axi_arready,
    input  wire [255:0] axi_rdata,
    input  wire         axi_rvalid,
    input  wire         axi_rlast,
    output wire         axi_rready,

    input  wire         fifo_almost_full,
    output wire         fifo_wr_en,
    output wire [255:0] fifo_wr_data,

    input wire          current_frame_flag
);

    parameter FRAME_WORDS = 28'd460800;
    parameter BUFFER_1_OFFSET = 28'h040_0000;
    reg [27:0] base_addr;
    assign axi_arid   = 4'd0;
    
    // 尊重 FIFO 的反压机制，FIFO 快满时停止接收
    assign axi_rready = 1'b1; 

    // 只有在真正的读取状态，且握手成功时，才写入 FIFO
    assign fifo_wr_en = axi_rvalid && axi_rready && (state == READ_DATA);
    assign fifo_wr_data = axi_rdata;

    parameter IDLE = 3'd0, WAIT_FIFO = 3'd1, READ_REQ = 3'd2, READ_DATA = 3'd3;
    reg [2:0]  state;
    reg [27:0] current_addr;

    always @(posedge core_clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= IDLE;
            axi_arvalid <= 1'b0;
            current_addr <= START_ADDR;
        end else begin
            case (state)
                IDLE: begin
                    if (send_trigger) begin
                        state <= WAIT_FIFO;
        // 摄像头在写 1，就读 0；摄像头在写 0，就读 1
                        base_addr <= (current_frame_flag == 1'b1) ? 28'h000_0000 : BUFFER_1_OFFSET;
                        current_addr <= (current_frame_flag == 1'b1) ? 28'h000_0000 : BUFFER_1_OFFSET;
                    end
                end
                WAIT_FIFO: begin
                    if (!fifo_almost_full) begin // 在发起请求前确保空间充足
                        state       <= READ_REQ;
                        axi_arvalid <= 1'b1;
                        axi_araddr  <= current_addr;
                        axi_arlen   <= 4'd15;
                    end
                end
                READ_REQ: begin
                    if (axi_arvalid && axi_arready) begin
                        axi_arvalid <= 1'b0;
                        state       <= READ_DATA;
                    end
                end
                READ_DATA: begin
                    // 握手成功并且是最后一拍时，更新地址并结束本次 Burst
                    if (axi_rvalid && axi_rlast && axi_rready) begin
                        current_addr <= current_addr + 28'd128;
                        if (current_addr >= base_addr + END_ADDR - 28'd128)
                            state <= IDLE;
                        else
                            state <= WAIT_FIFO;
                    end
                end
                default: state <= IDLE;
            endcase
        end
    end
endmodule