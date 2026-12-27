# Bedlam

Bedlam is a locally maintained, WardRV-based SoC derived from the PicoSoC design. Its RTL, firmware, and build description live in this repository; Bedlam does not depend on the PicoSoC core. Changes to Bedlam can therefore evolve independently.

The SoC keeps PicoSoC's user-side peripherals: switches, LEDs, UART, SPI, I2C, PWM, timer, CRC, spinlock, mailbox, GIC, and RAM. It has one WardRV hart. OpenBlaze, CPU redundancy (lock-step/TMR), the supervisor SoC, and fault injection are not part of Bedlam's configuration.

## Build setup

Bedlam is a FuseSoC core with identifier `asylum:soc:Bedlam:1.0.0` and top-level entity `Bedlam_top`. Add the Asylum IP library and this repository to FuseSoC, then run the WardRV synthesis/lint target:

```sh
fusesoc library add https://github.com/deuskane/asylum-cores --global
fusesoc library add . --global
fusesoc run --target=lint_ghdl_synth asylum:soc:Bedlam
```

The target builds the example identity firmware in `esw/demo/user_identity.c`. Edit the Bedlam RTL in `hdl/` and its core/build configuration in `Bedlam.core` as needed.

## License

Apache-2.0. Bedlam's starting point was the Apache-2.0-licensed PicoSoC project; third-party IP dependencies retain their own licenses and notices.
