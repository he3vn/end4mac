#!/usr/bin/perl
# Loads End4Mac's now-playing helper (libEnd4MacNowPlaying.dylib) into perl,
# one of Apple's binaries, and runs it: `watch` prints what plays now and each
# change as JSON lines; `send COMMAND` sends a media command to the playing app.
# MediaRemote only answers Apple's own processes on macOS 15.4 and later, which
# is why End4Mac asks through perl instead of calling it itself.
use strict;
use warnings;
use DynaLoader;

$| = 1;
my ($library, $mode) = @ARGV;
die "usage: now-playing.pl LIB watch | send COMMAND [SECONDS]\n" unless defined $library && defined $mode;
die "unknown mode $mode\n" unless $mode eq "watch" || $mode eq "send";
my $handle = DynaLoader::dl_load_file($library, 0) or die DynaLoader::dl_error() . "\n";
my $entry = DynaLoader::dl_find_symbol($handle, "end4mac_now_playing_$mode") or die DynaLoader::dl_error() . "\n";
DynaLoader::dl_install_xsub("main::run", $entry);
run();
