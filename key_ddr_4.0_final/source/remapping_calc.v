module remapping_calc (
    input  wire        clk,
    input  wire        rst_n,
    
    // 从延迟线过来的原始像素
    input  wire [7:0]  p_r_delayed, p_g_delayed, p_b_delayed,
    input  wire [7:0]  fm_in,      // 精细亮度 Fm
    
    // 增强后的输出像素
    output reg  [7:0]  pe_r, pe_g, pe_b
);

    wire [15:0] inv_fm;
    inv_fm_lut_rom u_inv_lut (
        .clk  (clk),
        .rst(~rst_n),
        .addr (fm_in),
        .rd_data (inv_fm)
    );

    wire [7:0] e_mod;
    emod_lut_rom u_emod_lut (
        .clk  (clk),
        .rst(~rst_n),
        .addr (fm_in),
        .rd_data (e_mod)
    );

    // 像素和E_mod打拍对齐
    reg [7:0] pr_reg, pg_reg, pb_reg;
    reg [7:0] e_mod_reg;
    always @(posedge clk) begin
        pr_reg    <= p_r_delayed;
        pg_reg    <= p_g_delayed;
        pb_reg    <= p_b_delayed;
        e_mod_reg <= e_mod;
    end

    // 计算 R = P * (1/Fm)
    reg [23:0] r_r_full, r_g_full, r_b_full;
    always @(posedge clk) begin
        r_r_full <= pr_reg * inv_fm;
        r_g_full <= pg_reg * inv_fm;
        r_b_full <= pb_reg * inv_fm;
    end
    
    // 计算 PE = R * E_mod
    reg [31:0] pe_r_full, pe_g_full, pe_b_full;
    always @(posedge clk) begin
        pe_r_full <= r_r_full * e_mod_reg;
        pe_g_full <= r_g_full * e_mod_reg;
        pe_b_full <= r_b_full * e_mod_reg;
    end

    // 恢复截位与饱和溢出保护
    always @(posedge clk) begin
        // 取出 [23:16] 作为实际像素值。如果 [31:24] 任意一比特为 1，说明结果大于255，直接钳位到上限 255 (8'hFF)
        pe_r <= (|pe_r_full[31:24]) ? 8'hFF : pe_r_full[23:16];
        pe_g <= (|pe_g_full[31:24]) ? 8'hFF : pe_g_full[23:16];
        pe_b <= (|pe_b_full[31:24]) ? 8'hFF : pe_b_full[23:16];
    end

endmodule


