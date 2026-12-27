#!/usr/bin/perl -w

use strict;
use postscriptbarcode;

my $bwipp;

if (@ARGV) {
    $bwipp = postscriptbarcode::BWIPP->new({filename => $ARGV[0]})
        || die 'Failed to load resource\n';
    my $ver = $bwipp->get_version() || die 'Failed to get version\n';
    print "Version: $ver\n";
} else {
    my $bwipp1 = postscriptbarcode::BWIPP->new({
        filename => "../../../build/monolithic_package/barcode.ps",
    }) || die 'Failed to load resource\n';

    $bwipp = postscriptbarcode::BWIPP->new({
        filename => "../../../build/monolithic/barcode.ps",
    }) || die 'Failed to load resource\n';

    my $ver = $bwipp1->get_version() || die 'Failed to get version\n';
    print "Packaged version: $ver\n";

    $ver = $bwipp->get_version() || die 'Failed to get version\n';
    print "Unpackaged version: $ver\n";

    my $ps = $bwipp1->emit_all_resources();
    my $lines = $ps=~tr/\n//;
    print "Packaged lines: $lines\n";
}

my $ps = $bwipp->emit_all_resources();
my $lines = $ps=~tr/\n//;
print "Unpackaged lines: $lines\n";

$ps = $bwipp->emit_required_resources("qrcode");
$lines = $ps=~tr/\n//;
print "qrcode resource lines: $lines\n";

$ps = $bwipp->emit_exec("qrcode", "Hello World", "eclevel=M");
$lines = $ps=~tr/\n//;
print "emit_exec lines: $lines\n";

my $encoders = $bwipp->list_encoders();
print "Encoders: " . scalar(@$encoders) . "\n";

my $families = $bwipp->list_families();
print "Families: " . scalar(@$families) . "\n";
for my $family (@$families) {
    my $members = $bwipp->list_family_members($family);
    print "  $family: " . scalar(@$members) . " members\n";
}

my $props = $bwipp->list_properties("qrcode");
print "qrcode properties: " . scalar(@$props) . "\n";
for my $prop (@$props) {
    print "  $prop: " . $bwipp->get_property("qrcode", $prop) . "\n";
}

my %prop_pairs = @{$bwipp->get_properties("qrcode")};
print "qrcode property pairs: " . scalar(keys %prop_pairs) . "\n";
for my $key (sort keys %prop_pairs) {
    print "  $key: $prop_pairs{$key}\n";
}

print "Hex string: " . $bwipp->emit_pshexstr("Hello") . "\n";

my $tmpl = $bwipp->emit_template(
    '%dat %opt %enc /uk.co.terryburton.bwipp findresource exec',
    'qrcode', 'Hello World', 'eclevel=M');
$lines = $tmpl=~tr/\n//;
print "Template lines: $lines\n";

# Data and options may contain zero bytes
$bwipp->emit_pshexstr("A\0B") eq '<410042>'
    or die "emit_pshexstr dropped a zero byte";
$bwipp->emit_template('%dat %opt', 'qrcode', "A\0B", "a\0b")
        eq '<410042> <610062>'
    or die "emit_template dropped a zero byte";
index($bwipp->emit_exec('qrcode', "A\0B", "a\0b"),
        "<410042>\n<610062>\n") >= 0
    or die "emit_exec dropped a zero byte";

1;
