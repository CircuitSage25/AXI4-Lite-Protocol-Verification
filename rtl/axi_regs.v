`timescale 1ns/1ps

// Four 32-bit registers at byte offsets 00, 04, 08 and 0C.
module axi_regs(
    input aclk,aresetn,
    input [7:0] awaddr, input [2:0] awprot, input awvalid, output awready,
    input [31:0] wdata, input [3:0] wstrb, input wvalid, output wready,
    output reg [1:0] bresp, output reg bvalid, input bready,
    input [7:0] araddr, input [2:0] arprot, input arvalid, output arready,
    output reg [31:0] rdata, output reg [1:0] rresp, output reg rvalid, input rready
);
    // PROT is accepted without access filtering. No combinational input-to-output paths.
    reg [31:0] bank[0:3];
    reg [7:0] address;
    reg [31:0] payload;
    reg [3:0] strobes;
    reg have_aw,have_w;
    assign awready = !have_aw && !bvalid;
    assign wready = !have_w && !bvalid;
    assign arready = !rvalid;
    function invalid(input [7:0] addr);
        invalid = |addr[7:4] || |addr[1:0];
    endfunction
    integer lane;
    always @(posedge aclk) begin
        if (!aresetn) begin
            have_aw <= 0;
            have_w <= 0;
            bvalid <= 0;
            bresp <= 0;
            for (lane=0;lane<4;lane=lane+1) bank[lane] <= 0;
        end else begin
            if (awvalid && awready) begin
                have_aw <= 1;
                address <= awaddr;
            end
            if (wvalid && wready) begin
                have_w <= 1;
                payload <= wdata;
                strobes <= wstrb;
            end
            if (have_aw && have_w) begin
                have_aw <= 0;
                have_w <= 0;
                bvalid <= 1;
                bresp <= invalid(address) ? 2'b10 : 2'b00;
                if (!invalid(address))
                    for (lane=0;lane<4;lane=lane+1)
                        if (strobes[lane])
                            bank[address[3:2]][8*lane +: 8] <= payload[8*lane +: 8];
            end else if (bvalid && bready) bvalid <= 0;
        end
    end

    // Nonblocking assignments give a simultaneous read the pre-write value.
    always @(posedge aclk) begin
        if (!aresetn) begin
            rvalid <= 0;
            rdata <= 0;
            rresp <= 0;
        end else if (arready && arvalid) begin
            rvalid <= 1;
            rresp <= invalid(araddr) ? 2'b10 : 2'b00;
            rdata <= invalid(araddr) ? 0 : bank[araddr[3:2]];
        end else if (rvalid && rready) rvalid <= 0;
    end
endmodule
