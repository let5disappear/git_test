`timescale 1ns / 1ps

module eth_udp_test#(
    parameter       LOCAL_MAC = 48'h11_11_11_11_11_11,
    parameter       LOCAL_IP  = 32'hC0_A8_01_0B, // 192.168.1.11
    parameter       LOCL_PORT = 16'h1F90,        // 8080
    parameter       DEST_IP   = 32'hC0_A8_01_69, // 192.168.1.105
    parameter       DEST_PORT = 16'h1F90         // 8080
)(
    input                rgmii_clk,
    input                rstn,
    input                gmii_rx_dv,
    input  [7:0]         gmii_rxd,
    output reg           gmii_tx_en,
    output reg [7:0]     gmii_txd,

    /********** 接收接口 *****************/         
    output               udp_rec_data_valid,         
    output [7:0]         udp_rec_rdata ,             
    output [15:0]        udp_rec_data_length,    
    output reg           led_test_ram    
);
    localparam ONE_SECOND_CNT = 32'd125_000_000;
    
    // === 状态机定义 ===
    parameter IDLE          = 9'b000_000_001 ;
    parameter ARP_REQ       = 9'b000_000_010 ;
    parameter ARP_SEND      = 9'b000_000_100 ;
    parameter ARP_WAIT      = 9'b000_001_000 ;
    parameter GEN_REQ       = 9'b000_010_000 ;
    parameter WRITE_RAM     = 9'b000_100_000 ;
    parameter SEND          = 9'b001_000_000 ;
    parameter WAIT          = 9'b010_000_000 ;
    parameter CHECK_ARP     = 9'b100_000_000 ;
    
    reg [8:0] state, state_n;
    reg [31:0] wait_cnt;

    // === 内部控制信号 ===
    wire        udp_ram_data_req;
    wire        udp_tx_req;
    wire        arp_request_req;
    wire        mac_send_end;
    reg         write_end;
    wire        mac_not_exist;
    wire        arp_found;
    wire [15:0] udp_send_data_length;

    // =================================================================
    // 1. 环形 RAM 的写指针
    // =================================================================
    reg [11:0] wr_addr;
    always @(posedge rgmii_clk) begin
        if (~rstn) wr_addr <= 12'd0;
        else if (udp_rec_data_valid) wr_addr <= wr_addr + 1'b1;
    end

    // =================================================================
    // 2. 动态长度锁存与发送触发
    // =================================================================
    reg [11:0] rd_addr;
    reg rx_valid_d1;
    reg has_data_to_send;
    reg [15:0] latched_len;

    always @(posedge rgmii_clk) begin
        if (~rstn) begin
            rx_valid_d1 <= 1'b0;
            has_data_to_send <= 1'b0;
            latched_len <= 16'd0;
        end else begin
            rx_valid_d1 <= udp_rec_data_valid;
            
            // 侦测下降沿：代表这一包收完
            if (udp_rec_data_valid == 1'b0 && rx_valid_d1 == 1'b1) begin
                latched_len <= {4'd0, (wr_addr - rd_addr)}; 
                has_data_to_send <= 1'b1;  // 扣动发送扳机
            end 
            else if (state == GEN_REQ) begin
                has_data_to_send <= 1'b0;
            end
        end
    end

    assign udp_send_data_length = latched_len;

    // =================================================================
    // 3. 主状态机 (无视 ARP 直接发车版)
    // =================================================================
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
            GEN_REQ:     state_n = (udp_ram_data_req) ? WRITE_RAM : GEN_REQ;
            WRITE_RAM:   state_n = (write_end) ? SEND : WRITE_RAM;
            SEND:        state_n = (mac_send_end) ? WAIT : SEND;
            
            // 收到数据后直接发车，跳过死板的 ARP 检查
            WAIT:        state_n = (has_data_to_send) ? GEN_REQ : WAIT; 
            CHECK_ARP:   state_n = GEN_REQ;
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

    // =================================================================
    // 4. 【已修改】读端控制逻辑 (完全去除 1 拍延迟)
    // =================================================================
    reg [15:0] tx_read_cnt;
    reg        ram_rd_en;         

    always @(posedge rgmii_clk) begin
        if (~rstn) begin
            write_end   <= 1'b0;
            tx_read_cnt <= 16'd0;
            ram_rd_en   <= 1'b0;
        end 
        else if (state == WRITE_RAM) begin
            // 1. 发出读请求
            if (tx_read_cnt < latched_len) begin
                ram_rd_en   <= 1'b1;
                tx_read_cnt <= tx_read_cnt + 16'd1;
            end else begin
                ram_rd_en   <= 1'b0;
            end
            
            // 2. 读取完毕判定
            if (tx_read_cnt == latched_len) write_end <= 1'b1;
            else write_end <= 1'b0;
            
        end else begin
            write_end   <= 1'b0;
            tx_read_cnt <= 16'd0;
            ram_rd_en   <= 1'b0;
        end
    end

    // 【核心剥离】：直接将读请求作为数据有效信号喂给底层 MAC，0 延迟！
    wire app_data_in_valid = ram_rd_en;

    // 读地址严格跟随着读使能递增
    always @(posedge rgmii_clk) begin
        if (~rstn) rd_addr <= 12'd0;
        else if (ram_rd_en) rd_addr <= rd_addr + 1'b1; 
    end

    // =================================================================
    // 5. 你的 RAM IP 核例化
    // =================================================================
    wire [7:0] ram_rd_data;

    eth_rx u_ring_buffer (
        .wr_clk  (rgmii_clk),           
        .wr_en   (udp_rec_data_valid),  
        .wr_addr (wr_addr),             
        .wr_data (udp_rec_rdata),       
        
        .rd_clk  (rgmii_clk),           
        .rd_addr (rd_addr),             
        .rd_data (ram_rd_data)          
    );

    // =================================================================
    // 6. 官方底层协议栈例化接口
    // =================================================================
    reg          gmii_rx_dv_1d;
    reg  [7:0]   gmii_rxd_1d;
    wire         gmii_tx_en_tmp;
    wire [7:0]   gmii_txd_tmp;
    
    always@(posedge rgmii_clk) begin
        if(rstn == 1'b0) begin gmii_rx_dv_1d <= 1'b0; gmii_rxd_1d <= 8'd0; end
        else             begin gmii_rx_dv_1d <= gmii_rx_dv; gmii_rxd_1d <= gmii_rxd; end
    end
      
    always@(posedge rgmii_clk) begin
        if(rstn == 1'b0) begin gmii_tx_en <= 1'b0; gmii_txd <= 8'd0; end
        else             begin gmii_tx_en <= gmii_tx_en_tmp; gmii_txd <= gmii_txd_tmp; end
    end
    
    udp_ip_mac_top #(
        .LOCAL_MAC(LOCAL_MAC), .LOCAL_IP(LOCAL_IP), .LOCL_PORT(LOCL_PORT),
        .DEST_IP(DEST_IP), .DEST_PORT(DEST_PORT)
    ) udp_ip_mac_top_inst (
        .rgmii_clk           (rgmii_clk),
        .rstn                (rstn),
        
        // 【关键】：这里接入的是无延迟的 valid 信号
        .app_data_in_valid   (app_data_in_valid),            
        .app_data_in         (ram_rd_data),          
        
        .app_data_length     (udp_send_data_length),
        .app_data_request    (udp_tx_req),
        .udp_send_ack        (udp_ram_data_req),
        .arp_req             (arp_request_req),
        .arp_found           (arp_found),
        .mac_not_exist       (mac_not_exist),
        .mac_send_end        (mac_send_end),
        .udp_rec_rdata       (udp_rec_rdata),        
        .udp_rec_data_length (udp_rec_data_length),
        .udp_rec_data_valid  (udp_rec_data_valid),   
        .mac_data_valid      (gmii_tx_en_tmp),
        .mac_tx_data         (gmii_txd_tmp),
        .rx_en               (gmii_rx_dv_1d),
        .mac_rx_datain       (gmii_rxd_1d)
    );


/*************test led******************/

    always@(posedge rgmii_clk) begin
        if(rstn == 1'b0) begin 
            led_test_ram <= 1'b0; 
        end else begin 
            if(wr_addr == 12'd1000)begin
                led_test_ram <= ~led_test_ram;
            end
        end
    end
endmodule