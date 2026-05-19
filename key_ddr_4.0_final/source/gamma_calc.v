module gamma_calc(
    input  wire [7:0]  diff,         // d = |Pmin - Gi|
    output reg  [14:0] gamma_fixed   // 15位定点数 (最大 16384)
);

always @(*) begin

    if (diff < 8'd14)
        gamma_fixed = 15'd16384 - ((diff << 8) + (diff << 7) + (diff << 5));      // 斜率: 416
    else if (diff < 8'd38)
        gamma_fixed = 15'd13631 - ((diff << 7) + (diff << 6) + (diff << 5));      // 斜率: 224
    else if (diff < 8'd46)
        gamma_fixed = 15'd10747 - ((diff << 7) + (diff << 4) + (diff << 2));      // 斜率: 148
    else if (diff < 8'd67)
        gamma_fixed = 15'd7966  - ((diff << 6) + (diff << 4) + (diff << 3));      // 斜率: 88
    else if (diff < 8'd95)
        gamma_fixed = 15'd5017  - ((diff << 5) + (diff << 3) + (diff << 2));      // 斜率: 44
    else if (diff < 8'd106)
        gamma_fixed = 15'd2364  - (diff << 4);                                    // 斜率: 16
    else if (diff < 8'd155) 
        gamma_fixed = 15'd1053  - ((diff << 2) + (diff << 1));                    // 斜率: 6
    else
        gamma_fixed = 15'd416;
end

endmodule
