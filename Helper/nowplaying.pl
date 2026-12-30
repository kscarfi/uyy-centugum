use strict; use warnings; use DynaLoader;
my $lib = DynaLoader::dl_load_file($ARGV[0], 0) or die DynaLoader::dl_error();
my $sym = DynaLoader::dl_find_symbol($lib, "centik_run") or die "no symbol";
DynaLoader::dl_install_xsub("main::centik_run", $sym);
centik_run();
