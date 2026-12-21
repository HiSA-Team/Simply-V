// Author: Salvatore Bramante <salvatore.bramante@imtlucca.it>
// Description: Verilator model of the FDSE primitive for the Xilinx IP netlists: 0/1 only,
//              IS_*_INVERTED not supported (unset in the netlists)

module FDSE #(
  parameter [0:0] INIT          = 1'b1,
  parameter [0:0] IS_C_INVERTED = 0,
  parameter [0:0] IS_D_INVERTED = 0,
  parameter [0:0] IS_S_INVERTED = 0
) (
  output reg Q = INIT,
  input      C,
  input      CE,
  input      D,
  input      S
);
  initial begin
    if (IS_C_INVERTED | IS_D_INVERTED | IS_S_INVERTED) begin
      $fatal(1, "FDSE: IS_*_INVERTED not supported");
    end
  end
  always @(posedge C) begin
    if (S) begin
      Q <= 1'b1;
    end
    else if (CE) begin
      Q <= D;
    end
  end
endmodule
