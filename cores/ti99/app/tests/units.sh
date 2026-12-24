# shellcheck shell=bash
# The units of ti99 (T280, the layout of ddt_novic and vc20 units.sh). tests/coreapp/run.sh sources this file at its end, with every variable
# and function of the shared harness set; the test programs, sources and headers of this folder win over the shared ones for this app (CORE_TESTS, find_src, tpath).
TESTS_TI99="$ROOT/cores/ti99/app/tests"
source "$TESTS_TI99/ti99_drv.sh"
ti99_drv_dir "$T/ti99tab" || { echo "coreapp: the TI-99/4A's driver table was not generated" >&2; exit 1; }   # ti99_regs.h names the registers through it
TI99LIB="$ROOT/cores/ti99/app/lib"   # the TI-99/4A's library lives in its own repository part (cores/ti99/app/lib), not in coreapp/cores
# TI-99/4A is its own app too (cores/ti99/app): ti99app CMD... builds like vc20app, with its library, its table and TEST_APP_TI99.
INC_TI99=(-DTEST_APP_TI99=1 -I"$TESTS_TI99" -DGOLDEN_DIR=\"$TESTS_TI99/golden\" -I"$TI99LIB" -I"$T/ti99tab/drv")
for i in "${INC[@]}"; do case "$i" in "-I$T/drv"|-DGOLDEN_DIR=*) ;; *) INC_TI99+=("$i") ;; esac; done
ti99app() { local INC=("${INC_TI99[@]}") CORE_TESTS="$TESTS_TI99" CA_APP=ti99 APPLIB="$TI99LIB"; "$@"; }
# T239.5 D4, D16: the TI-99/4A's units, built as its app (ti99app: its library cores/ti99/app/lib and its own table, the group ti99) - the units its TOML B
# (cores/ti99/app/sdk.toml) names for the steps 2 and 8 to 10 of its lane. The sources are the app's own: ti99.cc and the base's (no other core).
TI99C="ti99.cc ti99_tinfl.c menuctl.cc picklist.cc filemgr.cc menukeytab.cc menuflows.cc menuvlist.cc lineedit.cc menutree.cc $BASEL"
TI99D="desc_check.cc overlay.cc descrec.cc $TI99C"
ti99app run ti99 test_ti99.cc $TI99C
ti99app run ti99_memops test_memops.cc $SVC $TI99D
RARGS="$T/bundles/desc_own.bin" ti99app run ti99_desc test_desc.cc $TI99D
RARGS="$BUN/app" ti99app run ti99_descgen test_descgen.cc compiled_table.cc libfiles.cc libmenu.cc bundle.cc mediumwait.cc libload.cc screensvc.cc libscan.cc instfiles.cc instcore.cc start.cc handover.cc $TI99D
ti99app run ti99_hotkeys test_hotkeys.cc $TI99D
# T239.5 D13: every key of its menu against its golden (ti99_keywalk: golden/keywalk_ti99.txt, ids_ti99.txt) and its declaration over the API (ti99_uicover), TEST_APP_TI99
ti99app run ti99_keywalk test_keywalk.cc libfiles.cc instfiles.cc instcore.cc $TI99D
ti99app run ti99_uicover test_uicover.cc uiapp.cc libfiles.cc $SVC $TI99D
