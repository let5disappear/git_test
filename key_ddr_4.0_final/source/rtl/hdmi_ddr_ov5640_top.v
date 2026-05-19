`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company:Meyesemi 
// Engineer: Will
// Description: 保持原版所有约束和模块不变，仅在末端插入图像处理与UDP流水线
//////////////////////////////////////////////////////////////////////////////////
`define UD #1
//cmos1、cmos2二选一，作为视频源输入
`define CMOS_1      //cmos1作为视频输入；
//`define CMOS_2      //cmos2作为视频输入；

//假设我在这里进行了新代码的添加vxv女女


module hdmi_ddr_ov5640_top#(
	parameter MEM_ROW_ADDR_WIDTH   = 15         ,
	parameter MEM_COL_ADDR_WIDTH   = 10         ,
	parameter MEM_BADDR_WIDTH      = 3          ,
	parameter MEM_DQ_WIDTH         =  32        ,
	parameter MEM_DQS_WIDTH        =  32/8
)(
	input                                sys_clk              ,//50Mhz
//OV5647
    output  [1:0]                        cmos_init_done       ,//OV5640寄存器初始化完成
    //coms1	
    inout                                cmos1_scl            ,//cmos1 i2c 
    inout                                cmos1_sda            ,//cmos1 i2c 
    input                                cmos1_vsync          ,//cmos1 vsync
    input                                cmos1_href           ,//cmos1 hsync refrence,data valid
    input                                cmos1_pclk           ,//cmos1 pxiel clock
    input   [7:0]                        cmos1_data           ,//cmos1 data
    output                               cmos1_reset          ,//cmos1 reset
    //coms2
    inout                                cmos2_scl            ,//cmos2 i2c 
    inout                                cmos2_sda            ,//cmos2 i2c 
    input                                cmos2_vsync          ,//cmos2 vsync
    input                                cmos2_href           ,//cmos2 hsync refrence,data valid
    input                                cmos2_pclk           ,//cmos2 pxiel clock
    input   [7:0]                        cmos2_data           ,//cmos2 data
    output                               cmos2_reset          ,//cmos2 reset
//DDR
    output                               mem_rst_n                 ,
    output                               mem_ck                    ,
    output                               mem_ck_n                  ,
    output                               mem_cke                   ,
    output                               mem_cs_n                  ,
    output                               mem_ras_n                 ,
    output                               mem_cas_n                 ,
    output                               mem_we_n                  ,
    output                               mem_odt                   ,
    output      [MEM_ROW_ADDR_WIDTH-1:0] mem_a                     ,
    output      [MEM_BADDR_WIDTH-1:0]    mem_ba                    ,
    inout       [MEM_DQ_WIDTH/8-1:0]     mem_dqs                   ,
    inout       [MEM_DQ_WIDTH/8-1:0]     mem_dqs_n                 ,
    inout       [MEM_DQ_WIDTH-1:0]       mem_dq                    ,
    output      [MEM_DQ_WIDTH/8-1:0]     mem_dm                    ,
    output reg                           heart_beat_led            ,
    output                               ddr_init_done             ,
//MS72xx       
    output                               rstn_out                  ,
    output                               iic_tx_scl                ,
    inout                                iic_tx_sda                ,
    output                               hdmi_int_led              ,//HDMI_OUT初始化完成
//HDMI_OUT
    output                               pix_clk                   ,//pixclk                 
    output     reg                       vs_out                    , 
    output     reg                       hs_out                    , 
    output     reg                       de_out                    ,
    output     reg[7:0]                  r_out                     , 
    output     reg[7:0]                  g_out                     , 
    output     reg[7:0]                  b_out                     ,
//ethernet
    input                                rgmii_rxc                 ,
    input                                rgmii_rx_ctl              ,
    input         [3:0]                  rgmii_rxd                 ,
    output                               rgmii_txc                 ,
    output                               rgmii_tx_ctl              ,
    output         [3:0]                 rgmii_txd                 ,
    output                               phy_rstn                  ,
//ethernet led
    output      reg                      led                       ,
    output                               led_fifo_ready            ,
    output                               led_ddr                   ,
//send key
    input                                key_tx                    ,
    input                                key_tx_rgb                
);
/////////////////////////////////////////////////////////////////////////////////////
// ENABLE_DDR
    parameter CTRL_ADDR_WIDTH = MEM_ROW_ADDR_WIDTH + MEM_BADDR_WIDTH + MEM_COL_ADDR_WIDTH;//28
    parameter TH_1S = 27'd33000000;
/////////////////////////////////////////////////////////////////////////////////////
    reg  [15:0]                 rstn_1ms            ;
    wire                        cmos_scl            ;//cmos i2c clock
    wire                        cmos_sda            ;//cmos i2c data
    wire                        cmos_vsync          ;//cmos vsync
    wire                        cmos_href           ;//cmos hsync refrence,data valid
    wire                        cmos_pclk           ;//cmos pxiel clock
    wire   [7:0]                cmos_data           ;//cmos data
    wire                        cmos_reset          ;//cmos reset
    wire                        initial_en          ;
    wire[15:0]                  cmos1_d_16bit       ;
    wire                        cmos1_href_16bit    ;
    reg [7:0]                   cmos1_d_d0          ;
    reg                         cmos1_href_d0       ;
    reg                         cmos1_vsync_d0      ;
    wire                        cmos1_pclk_16bit    ;
    wire[15:0]                  cmos2_d_16bit       /*synthesis PAP_MARK_DEBUG="1"*/;
    wire                        cmos2_href_16bit    /*synthesis PAP_MARK_DEBUG="1"*/;
    reg [7:0]                   cmos2_d_d0          /*synthesis PAP_MARK_DEBUG="1"*/;
    reg                         cmos2_href_d0       /*synthesis PAP_MARK_DEBUG="1"*/;
    reg                         cmos2_vsync_d0      /*synthesis PAP_MARK_DEBUG="1"*/;
    wire                        cmos2_pclk_16bit    /*synthesis PAP_MARK_DEBUG="1"*/;
    wire[15:0]                  o_rgb565            ;
    wire                        pclk_in_test        ;
    wire                        vs_in_test          ;
    wire                        de_in_test          ;
    wire[15:0]                  i_rgb565            ;
    wire                        de_re               ;
//axi bus   
    wire [CTRL_ADDR_WIDTH-1:0]  axi_awaddr                 ;
    wire                        axi_awuser_ap              ;
    wire [3:0]                  axi_awuser_id              ;
    wire [3:0]                  axi_awlen                  ;
    wire                        axi_awready                ;/*synthesis PAP_MARK_DEBUG="1"*/
    wire                        axi_awvalid                ;/*synthesis PAP_MARK_DEBUG="1"*/
    wire [MEM_DQ_WIDTH*8-1:0]   axi_wdata                  ;
    wire [MEM_DQ_WIDTH*8/8-1:0] axi_wstrb                  ;
    wire                        axi_wready                 ;/*synthesis PAP_MARK_DEBUG="1"*/
    wire [3:0]                  axi_wusero_id              ;
    wire                        axi_wusero_last            ;
    wire [CTRL_ADDR_WIDTH-1:0]  axi_araddr                 ;
    wire                        axi_aruser_ap              ;
    wire [3:0]                  axi_aruser_id              ;
    wire [3:0]                  axi_arlen                  ;
    wire                        axi_arready                ;/*synthesis PAP_MARK_DEBUG="1"*/
    wire                        axi_arvalid                ;/*synthesis PAP_MARK_DEBUG="1"*/
    wire [MEM_DQ_WIDTH*8-1:0]   axi_rdata                  /* synthesis syn_keep = 1 */;
    wire                        axi_rvalid                 /* synthesis syn_keep = 1 */;
    wire [3:0]                  axi_rid                    ;
    wire                        axi_rlast                  ;
    reg  [26:0]                 cnt                        ;
    reg  [15:0]                 cnt_1                      ;
    wire axi_wvalid;
    /************M0************************/
    wire [CTRL_ADDR_WIDTH-1:0]  m0_araddr;
    wire [3:0]                  m0_arid;
    wire [3:0]                  m0_arlen;
    wire                        m0_arvalid;
    wire                        m0_arready;
    wire [MEM_DQ_WIDTH*8-1:0]   m0_rdata;
    wire                        m0_rvalid;
    wire                        m0_rlast;
    wire [3:0]                  m0_rid;
    wire                        m0_rready;
    /************M1**************************/
    wire [CTRL_ADDR_WIDTH-1:0]  m1_araddr;
    wire [3:0]                  m1_arid;
    wire [3:0]                  m1_arlen;
    wire [2:0]                  m1_arsize;
    wire [1:0]                  m1_arburst;
    wire                        m1_arvalid;
    wire                        m1_arready;
    wire [MEM_DQ_WIDTH*8-1:0]   m1_rdata;
    wire                        m1_rvalid;
    wire                        m1_rlast;
    wire [1:0]                  m1_rresp;
    wire                        m1_rready;
    /************M2**************************/
    wire [CTRL_ADDR_WIDTH-1:0]  m2_araddr;
    wire [3:0]                  m2_arid;
    wire [3:0]                  m2_arlen;
    wire [2:0]                  m2_arsize;
    wire [1:0]                  m2_arburst;
    wire                        m2_arvalid;
    wire                        m2_arready;
    wire [MEM_DQ_WIDTH*8-1:0]   m2_rdata;
    wire                        m2_rvalid;
    wire                        m2_rlast;
    wire [1:0]                  m2_rresp;
    wire [3:0]                  m2_rid;
    wire                        m2_rready;
    
/////////////////////////////////////////////////////////////////////////////////////
//PLL
    pll u_pll (
        .clkin1   (  sys_clk    ),//50MHz
        .clkout0  (  pix_clk    ),//74.25 720p@60
        .clkout1  (  cfg_clk    ),//10MHz
        .clkout2  (  clk_25M    ),//25M
        .pll_lock (  locked     )
    );
//配置7210
    ms72xx_ctl ms72xx_ctl(
        .clk             (  cfg_clk        ), //input       clk,
        .rst_n           (  rstn_out       ), //input       rstn,
        .init_over_tx    (  init_over_tx   ), //output      init_over,                                
        .init_over_rx    (  init_over_rx   ), //output      init_over,
        .iic_tx_scl      (  iic_tx_scl     ), //output      iic_scl,
        .iic_tx_sda      (  iic_tx_sda     ), //inout       iic_sda
        .iic_scl         (  iic_scl        ), //output      iic_scl,
        .iic_sda         (  iic_sda        )  //inout       iic_sda
    );
assign    hdmi_int_led    =    init_over_tx;
always @(posedge cfg_clk)
    begin
    	if(!locked)
    	    rstn_1ms <= 16'd0;
    	else
    	begin
    		if(rstn_1ms == 16'h2710)
    		    rstn_1ms <= rstn_1ms;
    		else
    		    rstn_1ms <= rstn_1ms + 1'b1;
    	end
    end
    
    assign rstn_out = (rstn_1ms == 16'h2710);
//配置CMOS///////////////////////////////////////////////////////////////////////////////////
//OV5640 register configure enable    
    power_on_delay	power_on_delay_inst(
    	.clk_50M                 (sys_clk        ),//input
    	.reset_n                 (1'b1           ),//input	
    	.camera1_rstn            (cmos1_reset    ),//output
    	.camera2_rstn            (cmos2_reset    ),//output	
    	.camera_pwnd             (               ),//output
    	.initial_en              (initial_en     ) //output		
    );
//CMOS1 Camera 
    reg_config	coms1_reg_config(
    	.clk_25M                 (clk_25M            ),//input
    	.camera_rstn             (cmos1_reset        ),//input
    	.initial_en              (initial_en         ),//input		
    	.i2c_sclk                (cmos1_scl          ),//output
    	.i2c_sdat                (cmos1_sda          ),//inout
    	.reg_conf_done           (cmos_init_done[0]  ),//output config_finished
    	.reg_index               (                   ),//output reg [8:0]
    	.clock_20k               (                   ) //output reg
    );
//CMOS2 Camera 
    reg_config	coms2_reg_config(
    	.clk_25M                 (clk_25M            ),//input
    	.camera_rstn             (cmos2_reset        ),//input
    	.initial_en              (initial_en         ),//input		
    	.i2c_sclk                (cmos2_scl          ),//output
    	.i2c_sdat                (cmos2_sda          ),//inout
    	.reg_conf_done           (cmos_init_done[1]  ),//output config_finished
    	.reg_index               (                   ),//output reg [8:0]
    	.clock_20k               (                   ) //output reg
    );
//CMOS 8bit转16bit///////////////////////////////////////////////////////////////////////////////////
//CMOS1
    always@(posedge cmos1_pclk)
        begin
            cmos1_d_d0        <= cmos1_data    ;
            cmos1_href_d0     <= cmos1_href    ;
            cmos1_vsync_d0    <= cmos1_vsync   ;
        end

    cmos_8_16bit cmos1_8_16bit(
    	.pclk           (cmos1_pclk       ),//input
    	.rst_n          (cmos_init_done[0]),//input
    	.pdata_i        (cmos1_d_d0       ),//input[7:0]
    	.de_i           (cmos1_href_d0    ),//input
    	.vs_i           (cmos1_vsync_d0    ),//input
    	.pixel_clk      (cmos1_pclk_16bit ),//output
    	.pdata_o        (cmos1_d_16bit    ),//output[15:0]
    	.de_o           (cmos1_href_16bit ) //output
    );
//CMOS2
    always@(posedge cmos2_pclk)
        begin
            cmos2_d_d0        <= cmos2_data    ;
            cmos2_href_d0     <= cmos2_href    ;
            cmos2_vsync_d0    <= cmos2_vsync   ;
        end

    cmos_8_16bit cmos2_8_16bit(
    	.pclk           (cmos2_pclk       ),//input
    	.rst_n          (cmos_init_done[1]),//input
    	.pdata_i        (cmos2_d_d0       ),//input[7:0]
    	.de_i           (cmos2_href_d0    ),//input
    	.vs_i           (cmos2_vsync_d0    ),//input
    	.pixel_clk      (cmos2_pclk_16bit ),//output
    	.pdata_o        (cmos2_d_16bit    ),//output[15:0]
    	.de_o           (cmos2_href_16bit ) //output
    );
//输入视频源选择//////////////////////////////////////////////////////////////////////////////////////////
`ifdef CMOS_1
assign     pclk_in_test    =    cmos1_pclk_16bit    ;
assign     vs_in_test      =    cmos1_vsync_d0      ;
assign     de_in_test      =    cmos1_href_16bit    ;
assign     i_rgb565        =    {cmos1_d_16bit[4:0],cmos1_d_16bit[10:5],cmos1_d_16bit[15:11]};//{r,g,b}
`elsif CMOS_2
assign     pclk_in_test    =    cmos2_pclk_16bit    ;
assign     vs_in_test      =    cmos2_vsync_d0      ;
assign     de_in_test      =    cmos2_href_16bit    ;
assign     i_rgb565        =    {cmos2_d_16bit[4:0],cmos2_d_16bit[10:5],cmos2_d_16bit[15:11]};//{r,g,b}
`endif
//////////////////////////////////////////////////////////////////////////////////////////////////////////
//修改ddr读写模块v1

wire current_frame_flag;

    fram_buf fram_buf(
        .ddr_clk        (  core_clk             ),
        .ddr_rstn       (  ddr_init_done        ),
        //data_in                                  
        .vin_clk        (  pclk_in_test         ),
        .wr_fsync       (  out_vsync            ),
        .wr_en          (  out_de               ),
        .wr_data        (  i_rgb565             ),
        //data_out
        .vout_clk       (  pix_clk              ),
        .rd_fsync       (  vs_o                 ),
        .rd_en          (  de_re                ),
        .vout_de        (  de_o                 ),
        .vout_data      (  o_rgb565             ),
        .init_done      (  init_done            ),
        //axi bus
        .axi_awaddr     (  axi_awaddr           ),
        .axi_awid       (  axi_awuser_id        ),
        .axi_awlen      (  axi_awlen            ),
        .axi_awsize     (                       ),
        .axi_awburst    (                       ),
        .axi_awready    (  axi_awready          ),
        .axi_awvalid    (  axi_awvalid          ),
        .axi_wdata      (  axi_wdata            ),
        .axi_wstrb      (  axi_wstrb            ),
        .axi_wlast      (  axi_wusero_last      ),
        .axi_wvalid     (  axi_wvalid           ),
        .axi_wready     (  axi_wready           ),
        .axi_bid        (  4'd0                 ),

        .axi_araddr     (   m0_araddr                    ),//axi_araddr//kong
        .axi_arid       (   m0_arid                    ),//axi_aruser_id//kong
        .axi_arlen      (   m0_arlen                    ),//axi_arlen//kong
        .axi_arsize     (                       ),
        .axi_arburst    (                       ),
        .axi_arvalid    (   m0_arvalid                    ),//axi_arvalid//kong
        .axi_arready    (   m0_arready         ),//axi_arready//1
        .axi_rready     (   m0_rready                    ),
        .axi_rdata      (   m0_rdata               ),//axi_rdata//0
        .axi_rvalid     (   m0_rvalid             ),//axi_rvalid//0
        .axi_rlast      (   m0_rlast            ),//axi_rlast//0
        .axi_rid        (   m0_rid            ), //axi_rid//0

        .current_frame_flag(current_frame_flag)
    );

/***********仲裁器************/
    axi_read_arbiter_3to1 #(
        .ADDR_WIDTH(CTRL_ADDR_WIDTH),
        .DATA_WIDTH(MEM_DQ_WIDTH*8),
        .ID_WIDTH(4)
    ) u_read_arbiter_3to1 (
        .clk        (core_clk),       // AXI 工作在 core_clk
        .rst_n      (ddr_init_done),  // DDR 初始化完成后复位释放

        // M0 接 fram_buf (最高优先级)
        .m0_araddr  (m0_araddr),  .m0_arid    (m0_arid),   .m0_arlen   (m0_arlen),
        .m0_arsize  (3'b110),     .m0_arburst (2'b01),     
        .m0_arvalid (m0_arvalid), .m0_arready (m0_arready),
        .m0_rdata   (m0_rdata),   .m0_rid     (m0_rid),    .m0_rresp   (),
        .m0_rlast   (m0_rlast),   .m0_rvalid  (m0_rvalid), .m0_rready  (m0_rready),

        // M1 
        .m1_araddr  (m1_araddr),  .m1_arid    (m1_arid),   .m1_arlen   (m1_arlen),
        .m1_arsize  (m1_arsize),  .m1_arburst (m1_arburst),
        .m1_arvalid (m1_arvalid), .m1_arready (m1_arready),
        .m1_rdata   (m1_rdata),   .m1_rid     (m1_rid),    .m1_rresp   (m1_rresp),
        .m1_rlast   (m1_rlast),   .m1_rvalid  (m1_rvalid), .m1_rready  (m1_rready),

        // M2 
        .m2_araddr  (m2_araddr),  .m2_arid    (m2_arid),   .m2_arlen   (m2_arlen),
        .m2_arsize  (m2_arsize),  .m2_arburst (m2_arburst),
        .m2_arvalid (m2_arvalid), .m2_arready (m2_arready),
        .m2_rdata   (m2_rdata),   .m2_rid     (m2_rid),    .m2_rresp   (m2_rresp),
        .m2_rlast   (m2_rlast),   .m2_rvalid  (m2_rvalid), .m2_rready  (m2_rready),

        // Slave 接 DDR 控制器
        .s_araddr   (axi_araddr), .s_arid     (axi_aruser_id), .s_arlen  (axi_arlen),
        .s_arsize   (),           .s_arburst  (), 
        .s_arvalid  (axi_arvalid),.s_arready  (axi_arready),
        .s_rdata    (axi_rdata),  .s_rid      (axi_rid),       .s_rresp  (),
        .s_rlast    (axi_rlast),  .s_rvalid   (axi_rvalid),    .s_rready (axi_rready)
    );

/////////////////////////////////////////////////////////////////////////////////////
//产生visa时序 
wire [11:0] x_act;
wire [11:0] y_act;

     sync_vg sync_vg(                            
        .clk            (  pix_clk              ),                               
        .rstn           (  ddr_init_done        ),                
        .vs_out         (  vs_o                 ),                                                                                                            
        .hs_out         (  hs_o                 ),            
        .de_out         (                       ), 
        .de_re          (  de_re                ),
        .x_act          (  x_act                ),   
        .y_act          (  y_act                )
    );
////////////////////////////////////////////////////////////////////////////////////////////
//ddr    
        DDR3_50H u_DDR3_50H (
             .ref_clk                   (sys_clk            ),
             .resetn                    (rstn_out           ),// input
             .ddr_init_done             (ddr_init_done      ),// output
             .ddrphy_clkin              (core_clk           ),// output
             .pll_lock                  (pll_lock           ),// output

             .axi_awaddr                (axi_awaddr         ),
             .axi_awuser_ap             (1'b0               ),
             .axi_awuser_id             (axi_awuser_id      ),
             .axi_awlen                 (axi_awlen          ),
             .axi_awready               (axi_awready        ),
             .axi_awvalid               (axi_awvalid        ),
             .axi_wdata                 (axi_wdata          ),
             .axi_wstrb                 (axi_wstrb          ),
             .axi_wready                (axi_wready         ),
             .axi_wusero_id             (                   ),
             .axi_wusero_last           (axi_wusero_last    ),
             // AXI读通道交给 仲裁器
             .axi_araddr                (axi_araddr         ),
             .axi_aruser_ap             (1'b0               ),
             .axi_aruser_id             (axi_aruser_id      ),
             .axi_arlen                 (axi_arlen          ),
             .axi_arready               (axi_arready        ),
             .axi_arvalid               (axi_arvalid        ),
             .axi_rdata                 (axi_rdata          ),
             .axi_rid                   (axi_rid            ),
             .axi_rlast                 (axi_rlast          ),
             .axi_rvalid                (axi_rvalid         ),

             .apb_clk                   (1'b0               ),
             .apb_rst_n                 (1'b1               ),
             .apb_sel                   (1'b0               ),
             .apb_enable                (1'b0               ),
             .apb_addr                  (8'b0               ),
             .apb_write                 (1'b0               ),
             .apb_ready                 (                   ), 
             .apb_wdata                 (16'b0              ),
             .apb_rdata                 (                   ),
             .apb_int                   (                   ),

             .mem_rst_n                 (mem_rst_n          ),
             .mem_ck                    (mem_ck             ),
             .mem_ck_n                  (mem_ck_n           ),
             .mem_cke                   (mem_cke            ),
             .mem_cs_n                  (mem_cs_n           ),
             .mem_ras_n                 (mem_ras_n          ),
             .mem_cas_n                 (mem_cas_n          ),
             .mem_we_n                  (mem_we_n           ),
             .mem_odt                   (mem_odt            ),
             .mem_a                     (mem_a              ),
             .mem_ba                    (mem_ba             ),
             .mem_dqs                   (mem_dqs            ),
             .mem_dqs_n                 (mem_dqs_n          ),
             .mem_dq                    (mem_dq             ),
             .mem_dm                    (mem_dm             ),
             //debug
             .debug_data                (                   ),
             .debug_slice_state         (                   ),
             .debug_calib_ctrl          (                   ),
             .ck_dly_set_bin            (                   ),
             .force_ck_dly_en           (1'b0               ),
             .force_ck_dly_set_bin      (8'h05              ),
             .dll_step                  (                   ),
             .dll_lock                  (                   ),
             .init_read_clk_ctrl        (2'b0               ),
             .init_slip_step            (4'b0               ),
             .force_read_clk_ctrl       (1'b0               ),
             .ddrphy_gate_update_en     (1'b0               ),
             .update_com_val_err_flag   (                   ),
             .rd_fake_stop              (1'b0               )
       );
//心跳信号
     always@(posedge core_clk) begin
        if (!ddr_init_done)
            cnt <= 27'd0;
        else if ( cnt >= TH_1S )
            cnt <= 27'd0;
        else
            cnt <= cnt + 27'd1;
     end

     always @(posedge core_clk)
        begin
        if (!ddr_init_done)
            heart_beat_led <= 1'd1;
        else if ( cnt >= TH_1S )
            heart_beat_led <= ~heart_beat_led;
        end

//上电自启动 + 拦截 VSYNC
reg out_vsync = 1'b0;
reg out_de    = 1'b0;
reg [1:0] capture_state = 2'd0;

always @(*) begin
    out_vsync = vs_in_test;
    out_de    = de_in_test;
end
                 
/////////////////////////////////////////////////////////////////////////////////////
wire key_tx_pressed;

ax_debounce key_tx_debounce(
    .clk            (cfg_clk),         // 使用系统配置时钟进行消抖
    .rst_n          (rstn_out),
    .button_in      (key_tx),          // 接入顶层的物理按键引脚
    .button_posedge (key_tx_pressed)   // 输出给 udp_axi_reader 的触发信号
);

//压缩+灰度 第一步图像预处理
    wire [255:0] axi_fifo_wdata;
    wire [15:0]  axi_fifo_rdata;
    wire [15:0]  resize_data;
    wire [7:0]   gray_data;
    wire [7:0]   udp_fifo_rdata;

    // 1. AXI 读取状态机
    wire axi_fifo_almost_full;
    wire axi_fifo_wr_en;

    udp_axi_reader u_udp_axi_reader (
        .core_clk        ( core_clk          ),
        .rst_n           ( ddr_init_done     ),
        .send_trigger    ( global_tx_gray_trigger    ),
        .axi_araddr      ( m1_araddr        ),
        .axi_arid        ( m1_arid     ),
        .axi_arlen       ( m1_arlen         ),
        .axi_arvalid     ( m1_arvalid       ),
        .axi_arready     ( m1_arready       ),
        .axi_rdata       ( m1_rdata         ),
        .axi_rvalid      ( m1_rvalid        ),
        .axi_rlast       ( m1_rlast         ),
        .axi_rready      ( m1_rready        ),
        .fifo_almost_full( axi_fifo_almost_full ), 
        .fifo_wr_en      ( axi_fifo_wr_en       ),
        .fifo_wr_data    ( axi_fifo_wdata       ),
        .current_frame_flag(current_frame_flag)
    );

    // 消抖后的宽脉冲 key_tx_pressed 去跨时钟提取 VSYNC
    reg [2:0] vs_sync_r;
    always @(posedge rgmii_clk) vs_sync_r <= {vs_sync_r[1:0], global_tx_gray_trigger};
    wire vsync_rgmii = vs_sync_r[1] & ~vs_sync_r[2];

    
    // AXI FIFO (写256，读16)
    wire axi_fifo_rd_empty, resize_ready;
    wire axi_fifo_rd_en = ~axi_fifo_rd_empty && resize_ready && !udp_fifo_almost_full;

    axi_to_video_fifo u_axi_fifo (
        .wr_clk(core_clk),
        .wr_rst(~ddr_init_done),
        .wr_en(axi_fifo_wr_en),
        .wr_data(axi_fifo_wdata),
        .wr_full(),
        .almost_full(axi_fifo_almost_full),
        .rd_clk(rgmii_clk),
        .rd_rst(~rstn_out),
        .rd_en(axi_fifo_rd_en),
        .rd_data(axi_fifo_rdata),
        .rd_empty(axi_fifo_rd_empty),      
        .almost_empty()
    );

    //Resize 模块 (1280x720 -> 320x320)
    wire resize_de, udp_fifo_almost_full;
    resize u_resize (
        .clk(rgmii_clk), .rst_n(rstn_out), .i_vsync(vsync_rgmii),
        .i_hsync(1'b0), .i_de(axi_fifo_rd_en), .i_data(axi_fifo_rdata),
        .o_ready(resize_ready), .i_stall(udp_fifo_almost_full),
        .o_vsync(), .o_hsync(), .o_de(resize_de), .o_data(resize_data)
    );

    //RGB转灰度模块
    wire gray_de;
    rgb2gray u_gray (
        .clk(rgmii_clk), .rst_n(rstn_out), .i_de(resize_de), .i_rgb565(resize_data),
        .o_de(gray_de), .o_gray(gray_data)
    );

    //UDP TX FIFO (写8，读8)
    // =========================================================================
    wire udp_fifo_rd_en, udp_fifo_rd_empty;
    eth_tx_fifo u_udp_fifo (
        .wr_clk(rgmii_clk),
        .wr_rst(~rstn_out),
        .wr_en(gray_de), 
        .wr_data(gray_data),
        .wr_full(),
        .almost_full(udp_fifo_almost_full), // 依然反压前面的 resize 模块
        .rd_clk(rgmii_clk),
        .rd_rst(~rstn_out),
        .rd_en(udp_fifo_rd_en),
        .rd_data(udp_fifo_rdata),
        .rd_empty(udp_fifo_rd_empty),     
        .almost_empty()
    );

    // UDP 发送控制逻辑
    reg [10:0] gray_byte_cnt;
    reg [15:0] available_pkts;
    reg [10:0] eth_rd_cnt;

    // 统计网络底层真正读出的数据包数量
    wire pkt_read_done = (udp_fifo_rd_en && (eth_rd_cnt == 11'd1023));
    
    always @(posedge rgmii_clk) begin
        if (~rstn_out) 
            eth_rd_cnt <= 0;
        // 发完整个有效包
        else if (udp_fifo_rd_en) begin
            if (eth_rd_cnt == 11'd1023) 
                eth_rd_cnt <= 0;
            else 
                eth_rd_cnt <= eth_rd_cnt + 1;
        end
    end

    // 判断前级灰度模块传出够不够1024
    wire add_token = (gray_de && (gray_byte_cnt == 11'd1023));
    wire sub_token = pkt_read_done;

    always @(posedge rgmii_clk or negedge rstn_out) begin
        if (!rstn_out) begin
            gray_byte_cnt  <= 0;
            available_pkts <= 0;
        end else begin
            
            if (vsync_rgmii) begin 
                gray_byte_cnt <= 0;
                available_pkts <= 0;
            end else if (gray_de) begin 
                if (gray_byte_cnt == 11'd1023) begin
                    gray_byte_cnt <= 0;
                end else begin
                    gray_byte_cnt <= gray_byte_cnt + 1;
                end
            end

            //读出一个有效包后就-1，存入就+1
            if (add_token && !sub_token) begin
                available_pkts <= available_pkts + 1;
            end else if (!add_token && sub_token) begin
                if (available_pkts > 0) 
                    available_pkts <= available_pkts - 1;
            end
        end
    end

    wire udp_data_ready = (available_pkts > 0);
/************ethernet base***********/
wire clk_125m;
wire clk_200m;
wire eth_pll_lock;

ref_clock eth_ref_clock(
    .clkout0 ( clk_200m  ), 
    .clkout1 ( clk_125m  ), 
    .pll_lock( eth_pll_lock ), 
    .clkin1  ( sys_clk   )  
);

reg  [3:0] setup_cnt = 4'hF;
reg  idelay_ctl_rst;

always @(posedge clk_200m) begin
    if(~rstn_out) setup_cnt <= 4'd0;
    else if(setup_cnt == 4'hF) setup_cnt <= setup_cnt;
    else setup_cnt <= setup_cnt + 1'b1;
end

always @(posedge clk_200m) begin
    if(~rstn_out) idelay_ctl_rst <= 1'b1;
    else if(setup_cnt == 4'hF) idelay_ctl_rst <= 1'b0;
    else idelay_ctl_rst <= 1'b1;
end 

wire rgmii_rxc_phase;
wire rgmii_rxc_phase_d;
wire rx_pll_lock;
pll_phase eth_pll_phase (
    .clkin1  (rgmii_rxc),       
    .pll_lock(rx_pll_lock),   
    .clkout0 (rgmii_rxc_phase),      
    .clkout1 (rgmii_rxc_phase_d)     
);
assign phy_rstn = rstn_out; // 给 PHY 芯片的复位信号

wire        rgmii_clk;
wire        rgmii_clk_90p;
wire        mac_rx_data_valid;
wire [7:0]  mac_rx_data;
wire        mac_data_valid;  
wire [7:0]  mac_tx_data;

rgmii_interface u_rgmii_interface(
    .rst                       (  ~rstn_out          ), 
    .rgmii_clk                 (  rgmii_clk          ), 
    .rgmii_clk_90p             (  rgmii_clk_90p      ), 
    .mac_tx_data_valid         (  mac_data_valid     ), 
    .mac_tx_data               (  mac_tx_data        ), 
    .mac_rx_error              (                     ),
    .mac_rx_data_valid         (  mac_rx_data_valid  ), 
    .mac_rx_data               (  mac_rx_data        ),                                                   
    .rgmii_rxc                 (  rgmii_rxc_phase    ), 
    .rgmii_rx_ctl              (  rgmii_rx_ctl       ), 
    .rgmii_rxd                 (  rgmii_rxd          ), 
    .rgmii_rxc_phase_d         (  rgmii_rxc_phase_d  ),                                           
    .rgmii_txc                 (  rgmii_txc          ), 
    .rgmii_tx_ctl              (  rgmii_tx_ctl       ), 
    .rgmii_txd                 (  rgmii_txd          )  
);

wire        udp_rx_valid;
wire [7:0]  udp_rx_data;
wire [7:0]  dynamic_char [0:7];


// 双通道网络发送模块 (复用底层 MAC 与 IP)
    wire [12:0] rd_data_count_rgb; 
    wire        udp_fifo_rd_en_rgb;
    wire [7:0]  udp_fifo_rdata_rgb;
    wire        udp_tx_ready_rgb; // 1200字节满包信号

    eth_udp_tx_from_fifo #(
        .LOCAL_MAC ( 48'ha0_b1_c2_d3_e1_e1 ),
        .LOCAL_IP  ( 32'hC0_A8_01_0B       ), 
        .LOCL_PORT ( 16'h1F90              ), 
        .DEST_IP   ( 32'hC0_A8_01_69       ), 
        .DEST_PORT ( 16'h1F90              )  
    ) u_eth_udp_tx_from_fifo (
        .rgmii_clk          ( rgmii_clk          ),
        .rstn               ( rstn_out           ),
        
        // --- 通道 1: 原有的灰度图发送 (1024字节/包) ---
        .fifo_rd_data_1     ( udp_fifo_rdata     ), 
        .fifo_data_ready_1  ( udp_data_ready     ), // 原有按键触发
        .fifo_rd_en_1       ( udp_fifo_rd_en     ), 
        
        // --- 通道 2: 新增的 Warp RGB 发送 (1200字节/包) ---
        .fifo_rd_data_2     ( udp_fifo_rdata_rgb ), 
        .fifo_data_ready_2  ( udp_tx_ready_rgb   ), // RGB 按键触发的满包信号
        .fifo_rd_en_2       ( udp_fifo_rd_en_rgb ), 
        
        // --- 官方底层协议栈 GMII 接口 ---
        .gmii_tx_en         ( mac_data_valid     ), 
        .gmii_txd           ( mac_tx_data        ), 
        .gmii_rx_dv         ( mac_rx_data_valid  ), 
        .gmii_rxd           ( mac_rx_data        ),
        .udp_rec_data_valid ( udp_rx_valid       ), 
        .udp_rec_rdata      ( udp_rx_data        )
    );


// OSD 解析与 HDMI 显示
    wire [15:0] box_x1, box_y1, box_x2, box_y2;
    wire [31:0] mat_00, mat_01, mat_02;
    wire [31:0] mat_10, mat_11, mat_12;
    wire [31:0] mat_20, mat_21, mat_22;

    udp_osd_parser u_udp_osd_parser (
        .udp_clk(rgmii_clk), .rst_n(rstn_out), .udp_valid(udp_rx_valid), .udp_data(udp_rx_data),
        .pix_clk(pix_clk),
        .char0(dynamic_char[0]), .char1(dynamic_char[1]), .char2(dynamic_char[2]), .char3(dynamic_char[3]),
        .char4(dynamic_char[4]), .char5(dynamic_char[5]), .char6(dynamic_char[6]), .char7(dynamic_char[7]),
        .box_x1(box_x1), .box_y1(box_y1), .box_x2(box_x2), .box_y2(box_y2),
        .mat_00(mat_00), .mat_01(mat_01), .mat_02(mat_02),
        .mat_10(mat_10), .mat_11(mat_11), .mat_12(mat_12),
        .mat_20(mat_20), .mat_21(mat_21), .mat_22(mat_22)
    );

/*******************************************/
    reg udp_rx_valid_d1, udp_rx_valid_d2;
    always @(posedge rgmii_clk or negedge rstn_out) begin
        if (!rstn_out) begin
            udp_rx_valid_d1 <= 1'b0;
            udp_rx_valid_d2 <= 1'b0;
        end else begin
            udp_rx_valid_d1 <= udp_rx_valid;
            udp_rx_valid_d2 <= udp_rx_valid_d1;
        end
    end

    // 识别收到的包类型 (通过抓取 udp_rx_valid 上升沿时的第一个字节)
    reg [7:0] rx_header;
    always @(posedge rgmii_clk) begin
        if (~udp_rx_valid_d1 & udp_rx_valid) begin
            rx_header <= udp_rx_data;
        end
    end

    wire udp_rx_done_pulse = ~udp_rx_valid_d1 & udp_rx_valid_d2;
    // 0x01代表YOLO坐标，0x02代表LPR字符
    wire yolo_done_pulse = udp_rx_done_pulse && (rx_header == 8'h01);
    wire lpr_done_pulse  = udp_rx_done_pulse && (rx_header == 8'h02);

    
    // 以太网收发状态机
    
    reg auto_mode;
    // 捕获物理开始按键的按下
    reg [2:0] auto_start_r;
    always @(posedge rgmii_clk) auto_start_r <= {auto_start_r[1:0], key_tx_pressed};
    wire auto_start_pulse = auto_start_r[1] & ~auto_start_r[2];

    always @(posedge rgmii_clk or negedge rstn_out) begin
        if (!rstn_out) auto_mode <= 1'b0;
        else if (auto_start_pulse) auto_mode <= 1'b1;
    end

    localparam AUTO_IDLE       = 3'd0;
    localparam WAIT_YOLO_DISP  = 3'd1;
    localparam TRIG_RGB_ST     = 3'd2;
    localparam WAIT_LPR_DISP   = 3'd3;
    localparam TRIG_GRAY_ST    = 3'd4;

    reg [2:0] auto_state;
    reg [31:0] delay_cnt;

    
    localparam DELAY_YOLO_MAX  = 32'd6_500_000;  // 100ms: 确保YOLO红框已经在屏幕上绘制完成
    localparam DELAY_LPR_MAX   = 32'd125_000_000; // 1000ms: 车牌字符停留1秒，方便人眼看清
    localparam DELAY_EMPTY_MAX = 32'd12_500_000;  // 100ms: 如果该帧没检测到车牌，快速重试，保持视频流不卡顿

    reg auto_trig_gray;
    reg auto_trig_rgb;

    always @(posedge rgmii_clk or negedge rstn_out) begin
        if (!rstn_out) begin
            auto_state <= AUTO_IDLE;
            delay_cnt <= 0;
            auto_trig_gray <= 0;
            auto_trig_rgb <= 0;
        end else begin
            auto_trig_gray <= 0;
            auto_trig_rgb <= 0;

            if (!auto_mode) begin
                auto_state <= AUTO_IDLE;
            end else begin
                case (auto_state)
                    AUTO_IDLE: begin
                        if (yolo_done_pulse) begin
                            delay_cnt <= 0;
                            auto_state <= WAIT_YOLO_DISP;
                        end else if (lpr_done_pulse) begin
                            delay_cnt <= 0;
                            auto_state <= WAIT_LPR_DISP;
                        end
                    end
                    WAIT_YOLO_DISP: begin
                        delay_cnt <= delay_cnt + 1;
                        if (box_x2 == 0 && box_y2 == 0) begin
                            // YOLO返回全0，说明没车牌。快速跳回发送下一帧灰度图
                            if (delay_cnt >= DELAY_EMPTY_MAX) auto_state <= TRIG_GRAY_ST;
                        end else begin
                            // 有车牌！稍微延时等待画面稳定，然后触发RGB 100x32切图
                            if (delay_cnt >= DELAY_YOLO_MAX) auto_state <= TRIG_RGB_ST;
                        end
                    end
                    TRIG_RGB_ST: begin
                        auto_trig_rgb <= 1;
                        auto_state <= AUTO_IDLE;
                    end
                    WAIT_LPR_DISP: begin
                        delay_cnt <= delay_cnt + 1;
                        // 字符显示足够的时间后，触发下一轮整体检测
                        if (delay_cnt >= DELAY_LPR_MAX) auto_state <= TRIG_GRAY_ST;
                    end
                    TRIG_GRAY_ST: begin
                        auto_trig_gray <= 1;
                        auto_state <= AUTO_IDLE;
                    end
                    default: auto_state <= AUTO_IDLE;
                endcase
            end
        end
    end

    // 跨时钟域处理：将 125MHz 的 auto_trig_gray 同步并展宽到 10MHz 的 cfg_clk 域
    reg auto_gray_toggle;
    always @(posedge rgmii_clk or negedge rstn_out) begin
        if (!rstn_out) auto_gray_toggle <= 1'b0;
        else if (auto_trig_gray) auto_gray_toggle <= ~auto_gray_toggle;
    end

    reg [2:0] auto_gray_sync;
    always @(posedge cfg_clk or negedge rstn_out) begin
        if (!rstn_out) auto_gray_sync <= 3'b0;
        else auto_gray_sync <= {auto_gray_sync[1:0], auto_gray_toggle};
    end
    wire auto_gray_pulse_cfg = auto_gray_sync[2] ^ auto_gray_sync[1];

    // 综合触发源：物理按键触发 | 状态机自动触发
    wire global_tx_gray_trigger = key_tx_pressed | auto_gray_pulse_cfg;
    /*********************************************/
    wire        rect_vs, rect_hs, rect_de;
    wire [15:0] rect_rgb;
    draw_rect #(.BORDER_WIDTH(4'd4), .RECT_COLOR(16'h07E0)) u_draw_rect (
        .clk(pix_clk), .rst_n(ddr_init_done),
        .point1_x(box_x1), .point1_y(box_y1), .point2_x(box_x2), .point2_y(box_y2),
        .in_vs(vs_o), .in_hs(hs_o), .in_de(de_o), .in_data(o_rgb565),
        .out_vs(rect_vs), .out_hs(rect_hs), .out_de(rect_de), .out_data(rect_rgb)
    );

    wire        osd_vs, osd_hs, osd_de;
    wire [15:0] osd_rgb;
    osd_text #(.TEXT_COLOR(16'hFFE0)) u_osd_text (
        .clk(pix_clk), .rst_n(ddr_init_done),
        .box_x1(box_x1), .box_y1(box_y1),
        .char0_idx(dynamic_char[0]), .char1_idx(dynamic_char[1]), .char2_idx(dynamic_char[2]), .char3_idx(dynamic_char[3]),
        .char4_idx(dynamic_char[4]), .char5_idx(dynamic_char[5]), .char6_idx(dynamic_char[6]), .char7_idx(dynamic_char[7]),
        .in_vs(rect_vs), .in_hs(rect_hs), .in_de(rect_de), .in_data(rect_rgb),
        .out_vs(osd_vs), .out_hs(osd_hs), .out_de(osd_de), .out_data(osd_rgb)
    );

    always@(posedge pix_clk) begin
        r_out  <= {osd_rgb[15:11], 3'b0};
        g_out  <= {osd_rgb[10:5],  2'b0};
        b_out  <= {osd_rgb[4:0],   3'b0}; 
        vs_out <= osd_vs;
        hs_out <= osd_hs;
        de_out <= osd_de;
    end

    // 跨时钟域与 RGB 按键触发逻辑
    wire key_rgb_pressed;
    ax_debounce key_rgb_debounce(
        .clk            (cfg_clk),         
        .rst_n          (rstn_out),
        .button_in      (key_tx_rgb),      
        .button_posedge (key_rgb_pressed)   
    );

    // 将 cfg_clk 的按键脉冲同步到 rgmii_clk 域
    reg [2:0] key_rgb_r;
    always @(posedge rgmii_clk) key_rgb_r <= {key_rgb_r[1:0], key_rgb_pressed};
    wire rgb_req_pulse = key_rgb_r[1] & ~key_rgb_r[2];


    // 将 pix_clk 的 VSYNC 同步到 rgmii_clk 域 (125MHz)
    reg vs_o_r1, vs_o_r2, vs_o_r3;
    always @(posedge rgmii_clk or negedge ddr_init_done) begin
        if (!ddr_init_done) {vs_o_r3, vs_o_r2, vs_o_r1} <= 3'b0;
        else {vs_o_r3, vs_o_r2, vs_o_r1} <= {vs_o_r2, vs_o_r1, vs_o};
    end
    wire vs_o_pos_rgmii = vs_o_r2 & ~vs_o_r3;  

    reg vs_o_d1_pix, vs_o_d2_pix;
    always @(posedge pix_clk or negedge ddr_init_done) begin
        if (!ddr_init_done) begin
            vs_o_d1_pix <= 1'b0;
            vs_o_d2_pix <= 1'b0;
        end else begin
            vs_o_d1_pix <= vs_o;
            vs_o_d2_pix <= vs_o_d1_pix;
        end
    end
    wire vs_o_pulse_pix = vs_o_d1_pix & ~vs_o_d2_pix;

    //生成100*32的图像数据 第二步图像处理
    reg bram_wr_done_pix;
    
    wire [10:0] net_wide = box_x2 - box_x1;
    wire [10:0] net_height = box_y2 - box_y1;

    reg [10:0] wide;
    reg [10:0] height;

    always @(posedge pix_clk or negedge ddr_init_done) begin
        if (!ddr_init_done) begin
            wide   <= 11'd0;
            height <= 11'd0;
        end else if (vs_o_pulse_pix) begin
            // 在每一帧的开头，锁死当前的车牌宽高
            wide   <= net_wide;
            height <= net_height;
        end
    end


    //确保BRAM存够了数据
    always @(posedge pix_clk or negedge ddr_init_done) begin
        if (!ddr_init_done) 
            bram_wr_done_pix <= 1'b0;
        else if (vs_o_pulse_pix) // 必须用单拍脉冲
            bram_wr_done_pix <= 1'b0;
        else if (bram_wr_en_safe && bram_wr_addr_new == height * wide - 1) // 171 * 108 - 1 = 18467
            bram_wr_done_pix <= 1'b1; 
    end
    /*always @(posedge pix_clk or negedge ddr_init_done) begin
        if (!ddr_init_done) 
            bram_wr_done_pix <= 1'b0;
        else if (vs_o_pulse_pix) 
            bram_wr_done_pix <= 1'b0;
        else if (bram_wr_en_safe && is_last_pixel) 
            bram_wr_done_pix <= 1'b1; 
    end*/


    // 跨时钟域，将完成标志同步到 Warp 所在的 rgmii_clk (125MHz) 域
    reg [2:0] wr_done_r;
    always @(posedge rgmii_clk or negedge ddr_init_done) begin
        if (!ddr_init_done) wr_done_r <= 3'b0;
        else wr_done_r <= {wr_done_r[1:0], bram_wr_done_pix};
    end
    wire warp_start_pulse = wr_done_r[1] & ~wr_done_r[2]; 

    
    reg do_warp_armed;
    always @(posedge rgmii_clk or negedge ddr_init_done) begin
        if (!ddr_init_done) 
            do_warp_armed <= 1'b0;
        else if (rgb_req_pulse | auto_trig_rgb ) 
            do_warp_armed <= 1'b1;  
        else if (warp_start_pulse && do_warp_armed) 
            do_warp_armed <= 1'b0;  
    end
    
    wire actual_warp_start = warp_start_pulse & do_warp_armed;

//dma读取第二步图像处理的数据
    wire       dma_pe_vld;
    wire [7:0] dma_pe_r, dma_pe_g, dma_pe_b;
    
    axi_read_dma_rgb565 #(
        .AXI_ADDR_WIDTH(CTRL_ADDR_WIDTH), .AXI_DATA_WIDTH(MEM_DQ_WIDTH*8),
        .IMG_WIDTH(12'd1280)
    ) u_my_dma (
        .axi_clk(core_clk), .axi_rst_n(ddr_init_done),
        .pixel_clk    (pix_clk),     
        .vsync        (vs_o_pulse_pix),
        .pixel_req    (1'b1),          
        .wr_frame_flag(current_frame_flag),

        .roi_x_start  (box_x1[11:0]),
        .roi_y_start  (box_y1[11:0]),
        .roi_x_end    (box_x2[11:0] + 15),
        .roi_y_end    (box_y2[11:0] + 10),

        .vld_out(dma_pe_vld), .pe_r(dma_pe_r), .pe_g(dma_pe_g), .pe_b(dma_pe_b),
        .axi_araddr(m2_araddr), .axi_arid(m2_arid), .axi_arlen(m2_arlen),
        .axi_arsize(m2_arsize), .axi_arburst(m2_arburst),
        .axi_arvalid(m2_arvalid), .axi_arready(m2_arready),
        .axi_rdata(m2_rdata), .axi_rvalid(m2_rvalid), .axi_rlast(m2_rlast),
        .axi_rresp(m2_rresp), .axi_rready(m2_rready)
    );

    wire       retinex_de;
    wire [7:0] retinex_r, retinex_g, retinex_b;
    retinex_top #(
        .DATA_WIDTH(8)
    ) u_retinex (
        .img_width(wide + 15),
        .img_height(height + 10),
        .clk        (pix_clk),       
        .rst_n      (ddr_init_done),
        .vld_in     (dma_pe_vld),
        .p_r(dma_pe_r), .p_g(dma_pe_g), .p_b(dma_pe_b),
        .vld_out    (retinex_de),
        .pe_r(retinex_r), .pe_g(retinex_g), .pe_b(retinex_b),
        .frame_sync (vs_o_pulse_pix)   
    );

    // BRAM 写入地址与右边界屏蔽
    reg [11:0] retinex_x_cnt; 
    reg [11:0] retinex_y_cnt; 

    always @(posedge pix_clk or negedge ddr_init_done) begin
        if (!ddr_init_done) begin
            retinex_x_cnt <= 12'd0; retinex_y_cnt <= 12'd0;
        end else if (vs_o_pulse_pix) begin  
            retinex_x_cnt <= 12'd0; retinex_y_cnt <= 12'd0;
        end else if (retinex_de) begin
            if (retinex_x_cnt == wide + 15 - 1) begin 
                retinex_x_cnt <= 12'd0; retinex_y_cnt <= retinex_y_cnt + 1'b1;
            end else begin
                retinex_x_cnt <= retinex_x_cnt + 1'b1;
            end
        end
    end

    wire bram_wr_en_safe = retinex_de && (retinex_x_cnt < wide) && (retinex_y_cnt < height);

   /* always @(posedge pix_clk or negedge ddr_init_done) begin
        if (!ddr_init_done) begin
            bram_wr_addr_new <= 15'd0;
        end else if (vs_o_pulse_pix) begin  
            bram_wr_addr_new <= 15'd0;
        end else if (bram_wr_en_safe) begin
            bram_wr_addr_new <= (retinex_y_cnt * 12'd117) + retinex_x_cnt;
        end
    end*/

    wire [14:0] bram_wr_addr_new = (retinex_y_cnt * wide) + retinex_x_cnt;

    // 完全同步于 rgmii_clk 的 BRAM
    wire [14:0] warp_ram_rd_addr;
    wire [23:0] bram_rd_data;
    wrap_buf init_wrap (
      .wr_data ( {retinex_r, retinex_g, retinex_b} ),   
      .wr_addr ( bram_wr_addr_new ),  
      .wr_en   ( bram_wr_en_safe ),     
      .wr_clk  ( pix_clk ),       
      .wr_rst  ( ~ddr_init_done ), 
      .rd_addr ( warp_ram_rd_addr[14:0] ), 
      .rd_data ( bram_rd_data ), 
      .rd_clk  ( rgmii_clk ),        
      .rd_rst  ( ~ddr_init_done )  
    );

    // Warp 矫正引擎
    wire        warp_fifo_wr_en;
    wire [15:0] warp_fifo_dst_x, warp_fifo_dst_y;
    wire [23:0] warp_fifo_wr_data;
    wire        warp_fifo_full;

    warp_correct_top u_warp_top(
        .CROP_W      (wide),
        .CROP_H      (height),

        .clk         (rgmii_clk),        
        .rst_n       (ddr_init_done),
        .start_pulse (actual_warp_start), 
        .done_flag   (),                 
        /*.h11(32'sd66778), .h12(32'sd0), .h13(32'sd688131),
        .h21(32'sd6351), .h22(32'sd72005), .h23(32'sd700425),
        .h31(32'sd33),    .h32(32'sd0),    .h33(32'sd65536), *///测试用矩阵
        .h11(mat_00), .h12(mat_01), .h13(mat_02),
        .h21(mat_10), .h22(mat_11), .h23(mat_12),
        .h31(mat_20), .h32(mat_21), .h33(mat_22), 
        .ram_rd_addr (warp_ram_rd_addr), 
        .ram_rd_data (bram_rd_data),     
        .fifo_wr_en  (warp_fifo_wr_en),
        .fifo_dst_x  (warp_fifo_dst_x), .fifo_dst_y(warp_fifo_dst_y),
        .fifo_wr_data(warp_fifo_wr_data),
        .fifo_wr_full(warp_fifo_full) 
    );

    // 24转8 串行漏斗
    wire        real_fifo_wr_en;
    wire [7:0]  real_fifo_wr_data;
    wire        real_fifo_full;
    reg  [1:0]  send_cnt;
    reg  [23:0] rgb_buffer;

    assign warp_fifo_full = real_fifo_full || (send_cnt != 2'd0);

    assign real_fifo_wr_en = !real_fifo_full && (
        (warp_fifo_wr_en && send_cnt == 2'd0) || 
        (send_cnt == 2'd1) || 
        (send_cnt == 2'd2)
    );

    // 
    assign real_fifo_wr_data = (send_cnt == 2'd0) ? warp_fifo_wr_data[15:8] : // 发G
                               (send_cnt == 2'd1) ? rgb_buffer[23:16]         : // 发R
                                                    rgb_buffer[7:0];           // 发B

    always @(posedge rgmii_clk or negedge ddr_init_done) begin
        if (!ddr_init_done) begin
            send_cnt   <= 2'd0;
            rgb_buffer <= 24'd0;
        end else begin
            if (!real_fifo_full) begin
                if (warp_fifo_wr_en && send_cnt == 2'd0) begin
                    rgb_buffer <= warp_fifo_wr_data; 
                    send_cnt   <= 2'd1;              
                end else if (send_cnt == 2'd1) begin
                    send_cnt   <= 2'd2;              
                end else if (send_cnt == 2'd2) begin
                    send_cnt   <= 2'd0;              
                end
            end
        end
    end

    // 纯同步 FIFO
    warp_fifo u_warp_udp_fifo (
      .clk          (rgmii_clk),          
      .rst          (~ddr_init_done),
      .wr_en        (real_fifo_wr_en),    
      .wr_data      (real_fifo_wr_data),  
      .wr_full      (real_fifo_full),     
      .almost_full  (),                   
      .rd_en        (udp_fifo_rd_en_rgb), 
      .rd_data      (udp_fifo_rdata_rgb), 
      .rd_empty     (),
      .almost_empty () 
    );

    // 1200 字节有效包控制逻辑
    reg [10:0] tx_byte_cnt;
    reg [10:0] rx_byte_cnt;
    reg [7:0]  rgb_pkts_ready;

    wire add_rgb_pkt = (real_fifo_wr_en && (tx_byte_cnt == 11'd1199));
    wire sub_rgb_pkt = (udp_fifo_rd_en_rgb && (rx_byte_cnt == 11'd1199));

    always @(posedge rgmii_clk or negedge ddr_init_done) begin
        if (!ddr_init_done) tx_byte_cnt <= 0;
        else if (real_fifo_wr_en) begin
            if (tx_byte_cnt == 11'd1199) tx_byte_cnt <= 0;
            else tx_byte_cnt <= tx_byte_cnt + 1;
        end
    end

    always @(posedge rgmii_clk or negedge ddr_init_done) begin
        if (!ddr_init_done) rx_byte_cnt <= 0;
        else if (udp_fifo_rd_en_rgb) begin
            if (rx_byte_cnt == 11'd1199) rx_byte_cnt <= 0;
            else rx_byte_cnt <= rx_byte_cnt + 1;
        end
    end

    always @(posedge rgmii_clk or negedge ddr_init_done) begin
        if (!ddr_init_done) rgb_pkts_ready <= 0;
        else begin
            if (add_rgb_pkt && !sub_rgb_pkt)
                rgb_pkts_ready <= rgb_pkts_ready + 1;
            else if (!add_rgb_pkt && sub_rgb_pkt && rgb_pkts_ready > 0)
                rgb_pkts_ready <= rgb_pkts_ready - 1;
        end
    end


    assign udp_tx_ready_rgb = (rgb_pkts_ready > 0);

// LED 心跳指示灯
// 测试用LED
    reg[31:0] cnt_timer;
    always @(posedge rgmii_rxc)begin
        cnt_timer <= cnt_timer + 1'b1;
        if(cnt_timer == 32'h1_fff_fff) begin
            led <= ~led;
            cnt_timer <= 32'h0;
        end
    end
    assign led_fifo_ready = (wide == 117);
    assign led_ddr = (mat_00 == 0);

endmodule