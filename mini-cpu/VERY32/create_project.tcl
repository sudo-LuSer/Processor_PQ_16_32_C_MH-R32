# Run with: vivado -mode batch -source create_project.tcl
set root [file normalize [file dirname [info script]]]
set project_dir [file join $root vivado_project]

create_project very_risc32 $project_dir -part xc7a100tcsg324-1 -force
set_property target_language VHDL [current_project]

set rtl_files [list \
    [file join $root rtl very_risc32_pkg.vhd] \
    [file join $root rtl uart_rx.vhd] \
    [file join $root rtl boot_loader.vhd] \
    [file join $root rtl very_risc32.vhd]]
add_files -norecurse $rtl_files
foreach f $rtl_files {
    set_property file_type {VHDL 2008} [get_files $f]
}
set_property top VERY_RISC32 [current_fileset]
update_compile_order -fileset sources_1

add_files -fileset sim_1 -norecurse [file join $root tb tb_very_risc32.vhd]
set_property file_type {VHDL 2008} [get_files [file join $root tb tb_very_risc32.vhd]]
set_property top tb_very_risc32 [get_filesets sim_1]
update_compile_order -fileset sim_1

puts "VERY-RISC-32 project created at $project_dir"
puts "Add the board-specific clock, UART and debug-port XDC constraints before implementation."
