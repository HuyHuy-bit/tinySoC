// SoC sequences: boot bounds, RAM sweep, UART, PWM, SPI, and full PIO opcode coverage
package soc_sequences_pkg;
    import tiny_uvm_pkg::*;
    import soc_agent_pkg::*;
    import soc_scoreboard_pkg::*;
    import tiny_coverage_pkg::*;

    class soc_full_seq extends uvm_sequence;
        soc_driver     drv;
        soc_scoreboard sb;
        tiny_coverage  cov;

        function new(string name = "soc_full_seq");
            super.new(name);
        endfunction

        virtual task body();
            bit ok;

            // 1. Reset check
            drv.reset_soc(4);
            sb.expect_cond(!drv.vif.ready && drv.vif.gpio_oe == 4'h0, "safe reset releases ready and gpio_oe");

            // 2. Empty upload (rejected)
            drv.begin_upload();
            sb.expect_cond(!drv.vif.ready && drv.vif.gpio_oe == 4'h0, "loader holds SoC in reset");
            drv.finish_upload();
            sb.expect_cond(!drv.vif.ready, "empty upload rejected");
            cov.record_boot_outcome("empty");

            // 3. Partial word upload (31 bits -> rejected)
            drv.begin_upload();
            drv.send_bits(32'h0, 31);
            drv.finish_upload();
            sb.expect_cond(!drv.vif.ready, "partial 31-bit upload rejected");
            cov.record_boot_outcome("partial");

            // 4. Reset during upload
            drv.begin_upload();
            drv.send_bits(32'h00000013, 32);
            drv.vif.rst <= 1'b1;
            drv.tick(2);
            sb.expect_cond(!drv.vif.ready && drv.vif.gpio_oe == 4'h0, "reset during upload safe");
            drv.reset_soc(4);
            cov.record_boot_outcome("rst_mid");

            // 5. 1-word upload (EBREAK -> accepted and halts)
            drv.begin_upload();
            drv.send_bits(32'h00100073, 32);
            drv.finish_upload();
            sb.expect_cond(drv.vif.ready, "1-word image accepted");
            drv.tick(10);
            sb.expect_cond(drv.vif.halted, "1-word image reaches EBREAK halt");

            // 6. Oversized upload (513 words -> rejected + overflow latched)
            drv.begin_upload();
            for (int i = 0; i < 513; i++) drv.send_bits(32'h00000013, 32);
            drv.finish_upload();
            sb.expect_cond(!drv.vif.ready, "513-word oversized upload rejected");

            // 7. Full 512-word upload -> accepted and halts only after 512th instruction
            drv.begin_upload();
            for (int i = 0; i < 512; i++) drv.send_bits(32'h00000013, 32);
            drv.finish_upload();
            sb.expect_cond(drv.vif.ready, "512-word full image accepted");
            drv.tick(257);
            sb.expect_cond(!drv.vif.halted, "512-word image not halted early");
            drv.tick(8);
            sb.expect_cond(drv.vif.halted, "512-word image halts at end");

            // 8. UART 8N1 firmware
            drv.upload_binary("build/soc/uart.bin", ok);
            sb.expect_cond(ok && drv.vif.ready, "UART binary uploaded");
            drv.tick(200);
            sb.expect_cond(!drv.vif.halted && drv.vif.gpio_oe == 4'h1 && drv.vif.gpio_out == 4'h1,
                           "UART idle high and waiting on GPIO 2");
            drv.vif.gpio_in <= 4'h4;
            begin
                int waited = 0;
                while (drv.vif.gpio_out !== 4'h0 && waited < 40) begin
                    drv.tick(1);
                    ++waited;
                end
                sb.expect_cond(drv.vif.gpio_out == 4'h0, "UART start bit observed");
            end
            begin
                logic [9:0] frame = {1'b1, 8'ha5, 1'b0};
                for (int b = 0; b < 10; b++) begin
                    for (int k = 0; k < 16; k++) begin
                        sb.expect_cond(drv.vif.gpio_oe == 4'h1 && drv.vif.gpio_out == {3'b0, frame[b]},
                                       $sformatf("UART 8N1 mismatch bit=%0d tick=%0d", b, k));
                        drv.tick(1);
                    end
                end
            end
            drv.tick(40);
            sb.expect_cond(drv.vif.halted && drv.vif.gpio_out == 4'h1, "UART RX readback and clean halt");
            cov.record_protocol("uart");

            // 9. Autonomous PWM firmware (hot reload without reset)
            drv.vif.gpio_in <= 4'h0;
            drv.upload_binary("build/soc/pwm.bin", ok);
            sb.expect_cond(ok && drv.vif.ready, "PWM binary uploaded");
            drv.tick(60);
            sb.expect_cond(drv.vif.halted && drv.vif.gpio_oe == 4'h8, "PWM runs after CPU halt");
            for (int i = 0; i < 3 && drv.vif.gpio_out == 4'h0; i++) drv.tick(1);
            for (int i = 0; i < 60; i++) begin
                sb.expect_cond(drv.vif.gpio_out == ((i % 3 == 0) ? 4'h8 : 4'h0), "PWM 1/3 duty cycle");
                drv.tick(1);
            end
            drv.reset_soc(4);
            sb.expect_cond(drv.vif.gpio_oe == 4'h0 && !drv.vif.ready, "reset releases PWM pins");
            cov.record_protocol("pwm");

            // 10. SPI mode 0 firmware
            drv.upload_binary("build/soc/spi.bin", ok);
            sb.expect_cond(ok && drv.vif.ready, "SPI binary uploaded");
            begin
                int t = 0;
                while (drv.vif.gpio_oe != 4'hb && t < 200) begin
                    drv.tick(1);
                    ++t;
                end
                sb.expect_cond(drv.vif.gpio_oe == 4'hb && drv.vif.gpio_out == 4'h8, "SPI idle state");
                t = 0;
                while (drv.vif.gpio_out == 4'h8 && t < 20) begin
                    drv.tick(1);
                    ++t;
                end
                sb.expect_cond(drv.vif.gpio_out == 4'h0, "SPI CS asserted");
            end
            drv.tick(4);
            begin
                logic [7:0] mosi_val = 8'h96;
                logic [7:0] miso_val = 8'h3d;
                for (int b = 7; b >= 0; b--) begin
                    drv.vif.gpio_in <= {1'b0, miso_val[b], 2'b00};
                    for (int k = 0; k < 24; k++) begin
                        logic sck = (k >= 4 && k < 16) ? 1'b1 : 1'b0;
                        sb.expect_cond(drv.vif.gpio_out == {2'b00, sck, mosi_val[b]},
                                       $sformatf("SPI mode 0 mismatch bit=%0d cyc=%0d", b, k));
                        drv.tick(1);
                    end
                end
            end
            sb.expect_cond(drv.vif.gpio_out == 4'h8, "SPI CS released");
            drv.tick(30);
            sb.expect_cond(drv.vif.halted, "SPI clean halt after RX check");
            cov.record_protocol("spi");

            // 11. RAM sweep & bounds firmware
            drv.vif.gpio_in <= 4'h0;
            drv.upload_binary("build/soc/ram.bin", ok);
            sb.expect_cond(ok && drv.vif.ready, "RAM binary uploaded");
            begin
                int t = 0;
                while (!drv.vif.halted && t < 10000) begin
                    drv.tick(1);
                    ++t;
                end
                sb.expect_cond(drv.vif.halted && drv.vif.gpio_oe == 4'h5, "RAM sweep clean halt");
            end

            // 12. Dedicated PIO full-opcode & PC-wrap firmware
            drv.upload_binary("build/dv/pio_cov.bin", ok);
            sb.expect_cond(ok && drv.vif.ready, "PIO coverage binary uploaded");
            // Wait for WAIT pin 2 == 1 at slot 7
            begin
                int t = 0;
                while (!(drv.vif.pio_running && drv.vif.pio_insn[15:12] == 4'd5 && drv.vif.pio_insn[2] == 1'b1) && t < 500) begin
                    drv.tick(1);
                    ++t;
                end
                sb.expect_cond(t < 500, "PIO reached WAIT 1");
                drv.tick(4); // hold in WAIT stall for coverage
                drv.vif.gpio_in <= 4'h4;
                t = 0;
                while (!(drv.vif.pio_running && drv.vif.pio_insn[15:12] == 4'd5 && drv.vif.pio_insn[2] == 1'b0) && t < 100) begin
                    drv.tick(1);
                    ++t;
                end
                sb.expect_cond(t < 100, "PIO reached WAIT 0");
                drv.tick(4);
                drv.vif.gpio_in <= 4'h0;
                t = 0;
                while (!drv.vif.halted && t < 500) begin
                    drv.tick(1);
                    ++t;
                end
                sb.expect_cond(drv.vif.halted && drv.vif.gpio_oe == 4'h3 && drv.vif.gpio_out == 4'h5,
                               "PIO coverage firmware passed and halted cleanly");
            end
        endtask
    endclass
endpackage
