#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
root=$PWD
export TOP=core LIB=$PWD/build/typ.lib
echo "8d540a4d4cf6d09d27c87ad067857a9c0c2eeb023ab7a56e058cd3113db4e9b1  $LIB" | sha256sum -c -
params=""
case $1 in
    dual) ;;
    nofold) params="chparam -set FOLD 0 core" ;;
    scalar) params="chparam -set DUAL 0 -set FOLD 0 core" ;;
    tiny_soc) TOP=tiny_soc ;;
    *) exit 2 ;;
esac

out=build/$1
mkdir -p "$out"
cd "$out"
echo 'set_driving_cell BUF_X2
set_load 5' > abc.constr

# Keep source ordering stable across the flat src/ layout and the routed netlist.
sources=("$root"/src/{decode_stage,register_file,execute,execute_stage,fetch_stage,core,tiny_pio,serial_boot,tiny_soc,word_bank}.sv)

# Preserve the adder trees and use three-input cuts in both builds.
yosys -ql synth.log -p "
read_liberty -lib -ignore_miss_func $LIB
read_verilog -sv ${sources[*]}
$params
synth -top $TOP -flatten -noabc
dfflibmap -liberty $LIB
abc -script $root/synth/k3.abc -dont_use NOR4_X1 -dont_use OAI33_X1 -dont_use AOI211_X1 -dont_use OAI211_X1 -liberty $LIB -constr abc.constr
clean -purge
check -assert
stat -liberty $LIB
write_verilog -noattr -noexpr -simple-lhs net.v"
PERIOD=1.000 sta -no_init -exit "$root/synth/timing.tcl" > sta.log 2>&1
grep 'Chip area' synth.log
grep -E 'Error|Warning|Endpoint|slack |tns' sta.log
yosys -q -p "read_liberty -lib -ignore_miss_func $LIB; read_verilog net.v; hierarchy -top $TOP; write_json net.json"
python3 "$root/synth/caps.py" | tee caps.log

python3 "$root/synth/check_sta.py"
test ! -s slew.rpt
test "$(grep -c 'slack (MET)' sta.log)" = 2
grep -q '^tns 0.00$' sta.log
