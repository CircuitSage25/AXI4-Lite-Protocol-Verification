`timescale 1ns/1ps
module top;
    bit aclk, aresetn;
    bit [7:0] awaddr, araddr;
    bit [2:0] awprot, arprot;
    bit awvalid, wvalid, arvalid, bready, rready;
    bit [31:0] wdata;
    bit [3:0] wstrb;
    wire awready, wready, arready, bvalid, rvalid;
    wire [1:0] bresp, rresp;
    wire [31:0] raw_data;
    bit fault;
    wire [31:0] rdata = raw_data ^ {31'b0,fault && rvalid};
    axi_regs dut(.rdata(raw_data), .*);
    always #5 aclk = ~aclk;

    // Once offered, each payload stays valid and stable through a stall.
    assert property (@(posedge aclk) disable iff (!aresetn)
        bvalid && !bready |=> bvalid && $stable(bresp)) else $fatal(1,"B stall violation");
    assert property (@(posedge aclk) disable iff (!aresetn)
        rvalid && !rready |=> rvalid && $stable({rdata,rresp})) else $fatal(1,"R stall violation");
    assert property (@(posedge aclk) disable iff (!aresetn)
        awvalid && !awready |=> awvalid && $stable({awaddr,awprot}));
    assert property (@(posedge aclk) disable iff (!aresetn)
        wvalid && !wready |=> wvalid && $stable({wdata,wstrb})) else $fatal(1,"W stall violation");
    assert property (@(posedge aclk) disable iff (!aresetn)
        arvalid && !arready |=> arvalid && $stable({araddr,arprot}));

    bit [31:0] model [4];
    bit covered [3][16][2];
    int writes, reads, bins_hit, errors, stalls;
    int aw_blocked, w_blocked, ar_blocked;
    always @(posedge aclk) if (aresetn) begin
        if (awvalid && !awready) aw_blocked++;
        if (wvalid && !wready) w_blocked++;
        if (arvalid && !arready) ar_blocked++;
    end
    task automatic tick;
        @(posedge aclk);
        if (aresetn && ((bvalid && !bready) || (rvalid && !rready))) stalls++;
        @(negedge aclk);
    endtask
    task automatic clear_bus;
        aresetn = 0; awvalid = 0; wvalid = 0; arvalid = 0; bready = 0; rready = 0;
        tick();
        assert (!bvalid && !rvalid) else $fatal(1,"reset failed to flush");
        foreach (model[k]) model[k] = 0;
        aresetn = 1;
    endtask
    task automatic check_read(input bit [31:0] expected,input bit bad);
        if (!rvalid || rdata !== expected || rresp !== (bad ? 2'd2 : 2'd0))
            $fatal(1,"AXI read mismatch addr=%h expected=%h actual=%h resp=%b",araddr,expected,rdata,rresp);
    endtask
    // order 0 = together, 1 = address first, 2 = data first.
    task automatic transfer(input byte unsigned addr, input bit [31:0] payload,
                            input bit [3:0] mask, input int order, wait_cycles);
        int index;
        bit bad;
        bit [31:0] previous, lane_mask;
        bad = addr > 12 || addr % 4 != 0;
        index = int'(addr) / 4;
        previous = bad ? 0 : model[index];
        awaddr = addr; araddr = addr; wdata = payload; wstrb = mask;
        awvalid = order != 2; wvalid = order != 1;
        assert (awready && wready && !bvalid) else $fatal(1,"write channel busy");
        tick();
        awvalid = 0; wvalid = 0;
        if (order != 0) begin
            repeat (2) begin
                assert (!bvalid && awready == (order==2) && wready == (order==1))
                    else $fatal(1,"partial write was not buffered");
                tick();
            end
            awvalid = order==2; wvalid = order==1;
            tick();
            awvalid = 0; wvalid = 0;
        end
        assert (arready && !bvalid) else $fatal(1,"unexpected response timing");
        // Read on commit edge must return the old value for this target.
        arvalid = 1; tick(); arvalid = 0;
        if (bad) errors++;
        else begin
            lane_mask = {{8{mask[3]}},{8{mask[2]}},{8{mask[1]}},{8{mask[0]}}};
            model[index] = (previous & ~lane_mask) | (payload & lane_mask);
            covered[order][mask][wait_cycles!=0] = 1;
        end
        repeat (wait_cycles) begin
            check_read(previous,bad);
            if (!bvalid || awready || wready || arready) $fatal(1,"stall lost response");
            tick();
        end
        if (!bvalid || bresp !== (bad ? 2'd2 : 2'd0)) $fatal(1,"AXI write response");
        check_read(previous,bad);
        bready = 1; tick(); bready = 0; writes++;
        if (bvalid) $fatal(1,"duplicate B response");
        check_read(previous,bad);
        rready = 1; tick(); rready = 0; reads++;
        assert (arready && !rvalid) else $fatal(1,"duplicate R response");
        arvalid = 1; tick(); arvalid = 0;
        check_read(bad ? 0 : model[index],bad);
        rready = 1; tick(); rready = 0; reads++;
    endtask

    // Keep three new requests asserted while both response slots are busy.
    // First store 11223344, then replace bytes 0 and 2 with DD and BB.
    task automatic blocked_requests;
        clear_bus();
        awaddr = 4; wdata = 32'h11223344; wstrb = 15;
        awvalid = 1; wvalid = 1;
        assert (awready && wready) else $fatal(1,"first write not accepted");
        tick();
        awvalid = 0; wvalid = 0;
        araddr = 4; arvalid = 1;
        assert (arready) else $fatal(1,"first read not accepted");
        tick();
        // Keep ARVALID high for a second read of the same location.
        awvalid = 1; wvalid = 1; wdata = 32'haabbccdd; wstrb = 5;
        repeat (3) begin
            check_read(0,0);
            if (!bvalid || bresp!=0 || awready || wready || arready)
                $fatal(1,"premature request acceptance");
            tick();
            if ($test$plusargs("UNSTABLE")) wdata = ~wdata;
        end
        // Release responses while leaving the new requests unchanged.
        bready = 1; rready = 1;
        tick(); writes++; reads++;
        bready = 0; rready = 0;
        assert (awready && wready && arready && !bvalid && !rvalid)
            else $fatal(1,"request slots did not reopen");
        tick();
        awvalid = 0; wvalid = 0; arvalid = 0;
        check_read(32'h11223344,0);
        rready = 1;
        tick(); reads++; rready = 0;
        if (!bvalid || bresp!=0 || !arready || rvalid) $fatal(1,"second write lost");
        bready = 1; arvalid = 1;
        tick(); writes++; bready = 0; arvalid = 0;
        check_read(32'h11bb33dd,0);
        rready = 1;
        tick(); reads++; rready = 0;
        if (bvalid || rvalid) $fatal(1,"extra response after drain");
    endtask

    initial begin
        fault = $test$plusargs("FAULT");
        if (!fault && !$test$plusargs("UNSTABLE")) begin $dumpfile("build/trace.vcd"); $dumpvars(0,top); end
        @(negedge aclk);
        clear_bus();
        transfer(0,32'h1234abcd,15,1,2);
        transfer(0,32'h55ffaa00,5,2,3);
        // Cancel an orphan address, an orphan data beat and both responses.
        awvalid=1; tick(); clear_bus();
        wvalid=1; tick(); clear_bus();
        awvalid=1; wvalid=1; tick(); awvalid=0; wvalid=0;
        arvalid=1; tick();
        assert (rvalid && bvalid) else $fatal(1,"reset case not reached");
        clear_bus();
        for (int addr=0;addr<16;addr+=4)
            for (int order=0;order<3;order++)
                for (int mask=0;mask<16;mask++)
                    for (int hold=0;hold<2;hold++)
                        transfer(8'(addr),32'hadc0ffee ^ (writes*32'h1020305),4'(mask),order,hold*3);
        for (int addr=0;addr<256;addr++)
            if (addr>12 || addr%4!=0) transfer(8'(addr),32'hdeadbeef,15,addr%3,1);
        // Null writes check that invalid addresses did not alias live registers.
        for (int addr=0;addr<16;addr+=4) transfer(8'(addr),0,0,0,0);
        blocked_requests();
        if (aw_blocked!=4 || w_blocked!=4 || ar_blocked!=4)
            $fatal(1,"missing request stalls");
        $display("STALL AW=%0d W=%0d AR=%0d | masked readback=11BB33DD",aw_blocked,w_blocked,ar_blocked);
        foreach (covered[i,j,k]) if (covered[i][j][k]) bins_hit++;
        if (bins_hit!=96 || errors!=252 || writes!=644 || reads!=1287) $fatal(1,"incomplete sweep");
        $display("PASS AXI | %0d writes | %0d reads | %0d invalid addresses | %0d/96 bins | %0d stalled cycles",writes,reads,errors,bins_hit,stalls);
        $finish;
    end
    initial #150000 $fatal(1,"AXI timeout");
endmodule
