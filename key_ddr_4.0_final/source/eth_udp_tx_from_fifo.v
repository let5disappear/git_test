`timescale 1ns / 1ps

module eth_udp_tx_from_fifo#(
    parameter       LOCAL_MAC = 48'h11_11_11_11_11_11,
    parameter       LOCAL_IP  = 32'hC0_A8_01_0B, 
    parameter       LOCL_PORT = 16'h1F90,        
    parameter       DEST_IP   = 32'hC0_A8_01_69, 
    parameter       DEST_PORT = 16'h1F90         
)(
    input                rgmii_clk,
    input                rstn,
    
    //通道 1: 原有的 320x320 灰度图 (1024字节/包)
    input  [7:0]         fifo_rd_data_1,       
    input                fifo_data_ready_1,    
    output wire          fifo_rd_en_1,         

    //通道 2: 新增的 100x32 RGB图 (1200字节/包)
    input  [7:0]         fifo_rd_data_2,       
    input                fifo_data_ready_2,    
    output wire          fifo_rd_en_2, 

    //官方底层协议栈 GMII 接口
    output reg           gmii_tx_en,
    output reg [7:0]     gmii_txd,
    input                gmii_rx_dv,
    input  [7:0]         gmii_rxd,
    output               udp_rec_data_valid,
    output [7:0]         udp_rec_rdata
);

    localparam ONE_SECOND_CNT = 32'd125_000_000;
    
    // 状态机定义
    parameter IDLE          = 9'b000_000_001 ;
    parameter ARP_REQ       = 9'b000_000_010 ;
    parameter ARP_SEND      = 9'b000_000_100 ;
    parameter ARP_WAIT      = 9'b000_001_000 ;
    parameter WAIT          = 9'b010_000_000 ;
    parameter GEN_REQ       = 9'b000_010_000 ;
    parameter READ_FIFO     = 9'b000_100_000 ;
    parameter SEND          = 9'b001_000_000 ;
    
    reg [8:0]  state, state_n;
    reg [31:0] wait_cnt;

    wire udp_ram_data_req, udp_tx_req, arp_request_req;
    wire mac_send_end, arp_found, mac_not_exist;
    reg  read_end;

    reg        tx_mode; // 0 代表通道1(灰度)，1 代表通道2(RGB)
    reg [15:0] current_payload_len;
    reg        has_data_to_send;
    reg [15:0] gap_cnt;

    always @(posedge rgmii_clk or negedge rstn) begin
        if (~rstn) begin
            gap_cnt <= 16'd0;
            has_data_to_send <= 1'b0;
            tx_mode <= 1'b0;
            current_payload_len <= 16'd1024;
        end else begin
            // 短暂延时
            if (state == SEND && mac_send_end)
                gap_cnt <= 16'd12500;
            else if (gap_cnt > 16'd0)
                gap_cnt <= gap_cnt - 1'b1;

            // 通道选择
            if (state == WAIT && (gap_cnt == 16'd0)) begin
                if (fifo_data_ready_1) begin
                    tx_mode <= 1'b0;
                    current_payload_len <= 16'd1024; // 通道1固定 1024
                    has_data_to_send <= 1'b1;
                end else if (fifo_data_ready_2) begin
                    tx_mode <= 1'b1;
                    current_payload_len <= 16'd1200; // 通道2固定 1200
                    has_data_to_send <= 1'b1;
                end
            end else if (state == GEN_REQ) begin
                has_data_to_send <= 1'b0;
            end
        end
    end

    // 数据路由与使能信号分发
    reg        fifo_rd_en_reg; 
    wire [7:0] current_fifo_data = (tx_mode == 1'b0) ? fifo_rd_data_1 : fifo_rd_data_2;
    assign fifo_rd_en_1 = (tx_mode == 1'b0) ? fifo_rd_en_reg : 1'b0;
    assign fifo_rd_en_2 = (tx_mode == 1'b1) ? fifo_rd_en_reg : 1'b0;
    wire app_data_in_valid = fifo_rd_en_reg;

    always @(posedge rgmii_clk) begin
        if (~rstn) state <= IDLE;
        else       state <= state_n;
    end
      
    always @(*) begin
        case(state)
            IDLE:        state_n = (wait_cnt == ONE_SECOND_CNT) ? ARP_REQ : IDLE;
            ARP_REQ:     state_n = ARP_SEND;
            ARP_SEND:    state_n = (mac_send_end) ? ARP_WAIT : ARP_SEND;
            ARP_WAIT:    state_n = (arp_found) ? WAIT : ((wait_cnt == ONE_SECOND_CNT) ? ARP_REQ : ARP_WAIT);
            WAIT:        state_n = (has_data_to_send) ? GEN_REQ : WAIT;
            GEN_REQ:     state_n = (udp_ram_data_req) ? READ_FIFO : GEN_REQ;
            READ_FIFO:   state_n = (read_end) ? SEND : READ_FIFO;
            SEND:        state_n = (mac_send_end) ? WAIT : SEND;
            default:     state_n = IDLE;
        endcase
    end

    assign udp_tx_req      = (state == GEN_REQ);
    assign arp_request_req = (state == ARP_REQ);
    
    always @(posedge rgmii_clk) begin
        if (~rstn || ((state==IDLE || state==WAIT || state==ARP_WAIT) && state != state_n)) wait_cnt <= 0;
        else if (state==IDLE || state==WAIT || state==ARP_WAIT) wait_cnt <= wait_cnt + 1'b1;
        else wait_cnt <= 0;
    end

    // 读 FIFO 控制逻辑 (使用动态 current_payload_len)
    reg [15:0] tx_read_cnt;
    always @(posedge rgmii_clk) begin
        if (~rstn) begin
            read_end       <= 1'b0;
            tx_read_cnt    <= 16'd0;
            fifo_rd_en_reg <= 1'b0;
        end 
        else if (state == READ_FIFO) begin
            // 用提前设计好的固定的以太帧包数来控制读结束
            if (tx_read_cnt < current_payload_len) begin
                fifo_rd_en_reg <= 1'b1;
                tx_read_cnt    <= tx_read_cnt + 16'd1;
            end else begin
                fifo_rd_en_reg <= 1'b0;
            end
            
            if (tx_read_cnt == current_payload_len) read_end <= 1'b1;
            else read_end <= 1'b0;
        end else begin
            read_end       <= 1'b0;
            tx_read_cnt    <= 16'd0;
            fifo_rd_en_reg <= 1'b0;
        end
    end

    //打拍缓冲
    reg          gmii_rx_dv_1d;
    reg  [7:0]   gmii_rxd_1d;
    wire         gmii_tx_en_tmp;
    wire [7:0]   gmii_txd_tmp;
    
    always@(posedge rgmii_clk) begin
        if(!rstn) begin gmii_rx_dv_1d <= 1'b0; gmii_rxd_1d <= 8'd0; end
        else      begin gmii_rx_dv_1d <= gmii_rx_dv; gmii_rxd_1d <= gmii_rxd; end
    end
      
    always@(posedge rgmii_clk) begin
        if(!rstn) begin gmii_tx_en <= 1'b0; gmii_txd <= 8'd0; end
        else      begin gmii_tx_en <= gmii_tx_en_tmp; gmii_txd <= gmii_txd_tmp; end
    end
    
    udp_ip_mac_top #(
        .LOCAL_MAC(LOCAL_MAC), .LOCAL_IP(LOCAL_IP), .LOCL_PORT(LOCL_PORT),
        .DEST_IP(DEST_IP), .DEST_PORT(DEST_PORT)
    ) udp_ip_mac_top_inst (
        .rgmii_clk           (rgmii_clk),
        .rstn                (rstn),
        .app_data_in_valid   (app_data_in_valid),     
        .app_data_in         (current_fifo_data),   //复用的数据
        .app_data_length     (current_payload_len), //动态包长
        .app_data_request    (udp_tx_req),
        .udp_send_ack        (udp_ram_data_req),
        .arp_req             (arp_request_req),
        .arp_found           (arp_found),
        .mac_not_exist       (mac_not_exist),
        .mac_send_end        (mac_send_end),
        .udp_rec_rdata       (udp_rec_rdata),        
        .udp_rec_data_length (),
        .udp_rec_data_valid  (udp_rec_data_valid),   
        .mac_data_valid      (gmii_tx_en_tmp),
        .mac_tx_data         (gmii_txd_tmp),
        .rx_en               (gmii_rx_dv_1d),
        .mac_rx_datain       (gmii_rxd_1d)
    );
endmodule