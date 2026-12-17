#!/usr/bin/env perl

# Barcode Writer in Pure PostScript
# https://bwipp.terryburton.co.uk
#
# Copyright (c) 2004-2026 Terry Burton

#
# Profile encoders by counting user-space instructions, which unlike times are
# repeatable on a loaded machine. Requires build/monolithic/barcode.ps, and either
# Linux perf or, where there are no hardware counters as on most virtual
# machines, valgrind.
#
#   profile_encoders.pl [options] measure CASES.tsv    Cost of each case
#   profile_encoders.pl [options] phases  CASES.tsv    Cost of each hooked phase
#   profile_encoders.pl [options] cases   CASES.tsv    Show the expanded cases
#   profile_encoders.pl --against OLD.ps [options] compare CASES.tsv
#                                                      Fail if cases cost more than
#                                                      they do with OLD.ps
#
#   --interp gs|xpost   Interpreter (default: gs)
#   --bin PATH          Interpreter binary (default: the interpreter from PATH)
#   --bwipp PATH        Alternative barcode.ps, for comparing builds
#   --only REGEX        Select cases by name
#   --scale N           Multiply the length of generated data (default: 1)
#   --state STATE       For phases: fresh (default) or warm
#   --reps N            Calls averaged for the warm figures (default: 10)
#   --jobs N            Parallel processes (default: 4)
#   --counter COUNTER   perf or valgrind (default: perf if it can count)
#   --against PATH      For compare: the barcode.ps to compare with
#   --tolerance PCT     For compare: permitted increase of a case (default: 25).
#                       Unrelated changes move a case by up to about 20%, since the
#                       cost of name lookups can follow memory layout
#   --median PCT        For compare: permitted median increase over the cases,
#                       and over those of linear symbols, which show a slowdown
#                       of shared code that is lost in a large symbol (default: 5)
#   --floor N           For compare: increase in millions of instructions below
#                       which a case never fails (default: 0.1)
#   --report            For compare: report the cases that cost more without
#                       failing for them
#
# PERF in the environment gives the perf binary.
#
# The states of a call:
#
#   cold    First call; lazy initialisation and FIFO caches are still to do
#   fresh   First call after preload, so only the FIFO caches are empty. This is
#           each request to a service that reverts to a preloaded baseline
#   warm    Repeated calls with identical input; everything is initialised
#
# Several files of cases may be given. In place of a file of cases, "examples"
# takes the example of every encoder from the metadata in barcode.ps.
#
# Each line of the cases file is tab separated, with # for comments:
#
#   name  encoder  weight  options  data
#
# where data is either lit:TEXT or gen:CLASS:LENGTH, with CLASS one of digits,
# upper, alnum, lower, text, url, base64, utf8 or bytes. The weight is carried
# to the output and is otherwise unused.
#

use strict;
use warnings;
use Cwd qw(abs_path);
use File::Basename;
use File::Temp qw(tempdir);
use Getopt::Long;

my $root = abs_path(dirname(__FILE__) . '/../..');
my %o = (
    interp => 'gs',
    bwipp  => "$root/build/monolithic/barcode.ps",
    only   => '.',
    scale  => 1,
    state  => 'fresh',
    reps   => 10,
    jobs   => 4,

    tolerance => 25,
    median    => 5,
    floor     => 0.1,
);
GetOptions(\%o, 'interp=s', 'bin=s', 'bwipp=s', 'only=s', 'scale=f', 'state=s', 'reps=i', 'jobs=i',
    'counter=s', 'against=s', 'tolerance=f', 'median=f', 'floor=f', 'report') or die "bad options\n";
my ($cmd, @casefiles) = @ARGV;
die "usage: $0 [options] measure|phases|cases|compare CASES.tsv\n"
    unless @casefiles && defined $cmd && $cmd =~ /^(measure|phases|cases|compare)$/;
die "bad --interp\n" unless $o{interp} =~ /^(gs|xpost)$/;
die "bad --state\n" unless $o{state} =~ /^(fresh|warm)$/;
$o{bin} //= $o{interp};
-f $o{bwipp} or die "missing $o{bwipp} (run make first)\n";
$o{bwipp} = abs_path($o{bwipp});

if ($cmd eq 'compare') {
    defined $o{against} && -f $o{against} or die "compare needs --against OLD.ps\n";
    $o{against} = abs_path($o{against});
}

# A distribution's perf may be a wrapper that refuses a kernel newer than its
# tools, for which an older perf serves
my $perf;
if (($o{counter} // 'perf') eq 'perf') {
    ($perf) = grep { `'$_' stat -x, -e instructions:u true 2>&1` =~ /^\d+,/m }
        $ENV{PERF} // 'perf', reverse sort glob '/usr/lib/linux-tools*/perf /usr/lib/linux-tools/*/perf';
}
$o{counter} //= defined $perf ? 'perf' : 'valgrind';
my @counter;
if ($o{counter} eq 'perf') {
    defined $perf or die "perf cannot count instructions\n";
    @counter = ($perf, 'stat', '-x,', '-e', 'instructions:u', '-o', '%s', '--');
} elsif ($o{counter} eq 'valgrind') {
    system('valgrind --version >/dev/null 2>&1') == 0 or die "no usable perf or valgrind\n";
    @counter = (qw(valgrind --tool=cachegrind --cache-sim=no --cachegrind-out-file=/dev/null), '--log-file=%s');
} else {
    die "bad --counter\n";
}

sub slurp {
    open my $f, '<', $_[0] or return '';
    local $/;
    return <$f> // '';
}

my $work = tempdir(CLEANUP => 1);

#
# Data generators: deterministic, with each length a prefix of a longer one
#
my $seed;
sub rnd { $seed = ($seed * 1103515245 + 12345) % 2147483648; return int($seed / 65536) % $_[0] }
sub pick { my $s = shift; return substr($s, rnd(length $s), 1) }

my @words = split ' ', 'the quick delivery of Order number 4271 to Our warehouse in Leeds was
    made on 12 March and signed for by a member staff; please quote this reference
    when Contacting support, or visit our website. Batch 88 contains mixed items';
my @uwords = ("\xc3\xa9t\xc3\xa9", "\xc3\xbcber", "\xd0\xbf\xd1\x80\xd0\xb8\xd0\xb2\xd0\xb5\xd1\x82",
    "\xe6\xbc\xa2\xe5\xad\x97", "\xc3\xa9cole", "price", "\xe2\x82\xac20", "code");

sub gen {
    my ($class, $len) = @_;
    $seed = 42;
    my $d = '';
    my $alnum = join '', 'A' .. 'Z', 0 .. 9;
    my $mixed = join '', 'A' .. 'Z', 'a' .. 'z', 0 .. 9;
    $d = 'https://www.example.com/' if $class eq 'url';
    while (length $d < $len) {
        $d .= $class eq 'digits' ? rnd(10)
            : $class eq 'upper'  ? pick(join '', 'A' .. 'Z')
            : $class eq 'alnum'  ? pick($alnum)
            : $class eq 'lower'  ? pick(join '', 'a' .. 'z')
            : $class eq 'base64' ? pick("$mixed+/")
            : $class eq 'bytes'  ? chr(rnd(256))
            : $class eq 'text'   ? $words[rnd(scalar @words)] . ' '
            : $class eq 'utf8'   ? $uwords[rnd(scalar @uwords)] . ' '
            : $class eq 'url'    ? (rnd(6) ? pick($mixed) : pick('/-?=&'))
            :                      die "unknown data class $class\n";
    }
    return substr($d, 0, $len);
}

my @cases;
sub add_case {
    my ($where, $name, $enc, $weight, $opts, $data) = @_;
    return unless $name =~ /$o{only}/;
    if    ($data =~ /^lit:(.*)$/s)       { $data = $1 }
    elsif ($data =~ /^gen:(\w+):(\d+)$/) { $data = gen($1, int($2 * $o{scale} + 0.5)) }
    else                                 { die "$where: bad data\n" }
    push @cases, { name => $name, enc => $enc, weight => $weight, opts => $opts, data => $data };
}
for my $casefile (@casefiles) {
    if ($casefile eq 'examples') {
        my ($enc, $exam);
        for (split /\n/, slurp($o{bwipp})) {
            if    (/^% --BEGIN ENCODER (\S+)--$/) { ($enc, $exam) = ($1) }
            elsif (/^% --EXAM: ?(.*)$/)           { $exam = $1 }
            elsif (/^% --EXOP: ?(.*)$/ && defined $exam) {
                add_case('examples', $enc, $enc, 1, $1, "lit:$exam");
            }
        }
    } else {
        open my $fh, '<', $casefile or die "$casefile: $!\n";
        while (<$fh>) {
            chomp;
            next if /^\s*(#|$)/;
            my @f = split /\t/, $_, 5;
            @f == 5 or die "$casefile:$.: expected 5 fields\n";
            add_case("$casefile:$.", @f);
        }
    }
}
@cases or die "no cases\n";

#
# Returns a program that makes $calls calls. With an $event it stops at that
# hook event of the last call; with an $event of -1 it lists them.
#
sub program {
    my ($case, %p) = @_;
    my $hex = unpack 'H*', $case->{data};
    $hex =~ s/(.{200})/$1\n/g;
    my $optshex = unpack 'H*', $case->{opts} . ($p{encode} ? ' dontdraw' : '');
    my $call = "0 0 moveto DATA OPTS /$case->{enc} /uk.co.terryburton.bwipp findresource exec"
        . ($p{encode} ? ' pop' : ' newpath');
    my ($state, $hooks) = ('', '');
    if (defined $p{event}) {
        $state = '/profile.ev [false 0] def';
        $hooks = '/hooks <<';
        for my $kind (qw(before after)) {  # Hooks are given: label /resource
            my $act = $p{event} < 0
                ? "(EVENT $kind ) print 64 string cvs print ( ) print print (\\n) print"
                : "pop pop profile.ev 1 get $p{event} eq { (DONE\\n) print flush quit } if";
            $hooks .= " /$kind { profile.ev 0 get { $act profile.ev 1 2 copy get 1 add put }"
                . ' { pop pop } ifelse } bind';
        }
        $hooks .= ' >>';
    }
    my $arm = defined $p{event} ? 'profile.ev 0 true put' : '';
    my $n = $p{calls} - 1;
    my $body = $p{calls} ? ($n ? "$n { $call } repeat\n" : '') . "$arm $call\n" : '';
    my $preload = $p{cold} ? '' : '/preload true';
    return <<"PS";
%!PS
currentglobal true setglobal
$state
/uk.co.terryburton.bwipp.global_ctx << $preload /enabledontdraw true $hooks >> def
setglobal
(${\($p{bwipp} // $o{bwipp})}) run
/DATA <$hex> def
/OPTS <$optshex> def
% Load the fonts and start the graphics machinery outside of the measurement
[/Helvetica /Courier] {
    findfont 10 scalefont setfont 0 0 moveto (0123456789ABCabc) dup stringwidth pop pop show
} forall
0 0 1 1 rectfill newpath
{ $body } stopped {
    (ERROR ) print \$error /errorname get 64 string cvs print (\\n) print
} { (DONE\\n) print } ifelse flush
quit
PS
}

my $serial = 0;
sub job {
    my ($case, %p) = @_;
    my $file = sprintf '%s/%06d.ps', $work, $serial++;
    open my $f, '>', $file or die "$file: $!\n";
    binmode $f;
    print $f program($case, %p);
    close $f;
    return $file;
}

# The instructions and output of a program that has run
sub result {
    my $file = shift;
    my ($count) = slurp("$file.count") =~ /^(\d+),|I\s+refs:\s+([\d,]+)/m ? $1 // $2 =~ tr{,}{}dr : undef;
    my $out = slurp("$file.out");
    die "$o{counter} gave no count: " . slurp("$file.count") . slurp("$file.err") . "\n"
        if $out =~ /^DONE$/m && !defined $count;
    return $out =~ /^DONE$/m ? [$count, $out]
        : [undef, $out =~ /^(ERROR .*)$/m ? $1 : 'ERROR no completion'];
}

my $on_done;  # Called with the index of each program as it finishes, to report progress

# Run programs in parallel, without the garbage collection of Ghostscript whose
# timing would swamp the differences; returns for each a pair of instructions and output
sub run_all {
    my @files = @_;
    my %index;
    my @argv = $o{interp} eq 'gs'
        ? ($o{bin}, qw(-q -dNOGC -dNOSAFER -dNOPAUSE -dBATCH -sDEVICE=nullpage))
        : ($o{bin}, qw(-q --no-sandbox -d null));
    my $next = 0;
    my $running = 0;
    while ($next < @files || $running) {
        while ($running < $o{jobs} && $next < @files) {
            my $file = $files[$next++];
            my $pid = fork // die "fork: $!\n";
            if (!$pid) {
                open STDIN,  '<', '/dev/null';
                open STDOUT, '>', "$file.out";
                open STDERR, '>', "$file.err";
                exec 'timeout', '600', map({ s/%s/$file.count/r } @counter), @argv, $file;
                exit 127;
            }
            $index{$pid} = $next - 1;
            $running++;
        }
        my $pid = wait;
        $running--;
        $on_done->($index{$pid}) if $on_done;
    }
    return map { result($_) } @files;
}

if ($cmd eq 'cases') {
    printf "%s\t%s\t%d\t%s\t%s\n", @$_{qw(name enc)}, length $_->{data}, @$_{qw(opts data)} for @cases;
    exit;
}

if ($cmd eq 'compare') {
    my $calls = 3;
    my @builds = ($o{against}, $o{bwipp});
    my @files = (
        map({ job($cases[0], bwipp => $_, calls => 0) } @builds),
        map { my $c = $_; map { job($c, bwipp => $_, calls => $calls) } @builds } @cases);
    my %linear;  # Encoders of linear symbols, from the metadata
    {
        my $enc;
        for (split /\n/, slurp($o{bwipp})) {
            if    (/^% --BEGIN ENCODER (\S+)--$/) { $enc = $1 }
            elsif (/^% --RNDR: renlinear$/)       { $linear{$enc} = 1 if defined $enc }
        }
    }
    my ($slower, $broken) = (0, 0);
    my (@change, @linchange, @base);
    my $row = sub {
        my $c = $cases[$_[0]];
        my @got = map { result($files[2 + 2 * $_[0] + $_]) } 0, 1;
        if (!defined $got[1][0]) { print "$c->{name}: $got[1][1]\n"; $broken++; return }
        my $new = ($got[1][0] - $base[1][0]) / $calls / 1e6;
        if (!defined $got[0][0]) {  # An encoder or option that the old build lacks
            if ($got[0][1] =~ /no completion/) { print "$c->{name}: old: $got[0][1]\n"; $broken++; return }
            printf "%-32s %10s %10.2f\n", $c->{name}, 'new', $new;
            return;
        }
        my $old = ($got[0][0] - $base[0][0]) / $calls / 1e6;
        my $bad = $new - $old > $o{floor} && $new > $old * (1 + $o{tolerance} / 100);
        $slower++ if $bad;
        push @change, 100 * ($new / $old - 1) if $old > 0;
        push @linchange, $change[-1] if $old > 0 && $linear{$c->{enc}};
        printf "%-32s %10.2f %10.2f %+7.1f%%%s\n", $c->{name}, $old, $new,
            $old > 0 ? 100 * ($new / $old - 1) : 0, $bad ? '  SLOWER' : '';
    };
    $| = 1;
    printf "%-32s %10s %10s %8s\n", 'case (M instructions)', 'old', 'new', 'change';

    # Each case is reported once it and those before it have been measured
    my (%done, $shown);
    $shown = 0;
    $on_done = sub {
        $done{$_[0]} = 1;
        return unless $done{0} && $done{1};
        if (!@base) {
            @base = map { result($files[$_]) } 0, 1;
            defined $_->[0] or die "cannot load barcode.ps: $_->[1]\n" for @base;
        }
        $row->($shown++) while $shown < @cases && $done{2 + 2 * $shown} && $done{3 + 2 * $shown};
    };
    run_all(@files);
    @change or die "no case could be compared with $o{against}\n";
    my ($median, $linmedian) = map { my @s = sort { $a <=> $b } @$_; @s ? $s[@s / 2] : 0 } \@change, \@linchange;
    my $broad = $median > $o{median} || $linmedian > $o{median};
    printf "%d slower by more than %g%%, %d broken, median change %+.1f%%, of linear symbols %+.1f%%%s\n",
        $slower, $o{tolerance}, $broken, $median, $linmedian, $broad ? '  SLOWER' : '';
    my $fail = $broken || !$o{report} && ($slower || $broad);
    print "To see which phase of a case grew, give each build as --bwipp to: $0 --only '^CASE\$' phases @casefiles\n"
        if $slower || $broad;
    exit($fail ? 1 : 0);
}

sub M { defined $_[0] ? sprintf '%.3f', $_[0] / 1e6 : '-' }

if ($cmd eq 'measure') {
    my @plan = (
        [ base   => calls => 0 ],
        [ cbase  => calls => 0, cold => 1 ],
        [ cold   => calls => 1, cold => 1 ],
        [ fenc   => calls => 1, encode => 1 ],
        [ ffull  => calls => 1 ],
        [ wenc1  => calls => 2, encode => 1 ],
        [ wencn  => calls => 2 + $o{reps}, encode => 1 ],
        [ wfull1 => calls => 2 ],
        [ wfulln => calls => 2 + $o{reps} ],
    );
    my @files;
    for my $c (@cases) {
        for (@plan) { my ($k, %p) = @$_; push @files, job($c, %p) }
    }
    my @res = run_all(@files);
    my @failed;
    print join("\t", qw(case encoder weight len fresh_encode fresh_render fresh_total
        warm_encode warm_render warm_total cold_total)), "\n";
    for my $c (@cases) {
        my %r;
        my $err;
        for (@plan) {
            my $got = shift @res;
            $r{ $_->[0] } = $got->[0];
            $err //= "$_->[0]: $got->[1]" unless defined $got->[0];
        }
        if ($err) { push @failed, "$c->{name}: $err"; next }
        my $fe = $r{fenc} - $r{base};
        my $ft = $r{ffull} - $r{base};
        my $we = ($r{wencn} - $r{wenc1}) / $o{reps};
        my $wt = ($r{wfulln} - $r{wfull1}) / $o{reps};
        print join("\t", @$c{qw(name enc weight)}, length $c->{data},
            map { M($_) } $fe, $ft - $fe, $ft, $we, $wt - $we, $wt, $r{cold} - $r{cbase}), "\n";
    }
    print STDERR scalar(@cases) . ' cases, ' . scalar(@failed) . " failed (figures are millions of instructions)\n";
    print STDERR "FAILED $_\n" for @failed;
    exit(@failed ? 1 : 0);
}

# phases: stop at each hook event in turn; the differences are the intervals
my $calls = $o{state} eq 'warm' ? 3 : 1;
my $failed = 0;
print join("\t", qw(case resource phase count self)), "\n";
for my $c (@cases) {
    my ($list) = run_all(job($c, calls => $calls, event => -1));
    if (!defined $list->[0]) { print STDERR "FAILED $c->{name}: $list->[1]\n"; $failed++; next }
    my @ev = map { [split] } $list->[1] =~ /^EVENT (.*)$/mg;
    my @res = run_all(job($c, calls => $calls - 1, event => -1),
        map({ job($c, calls => $calls, event => $_) } 0 .. $#ev), job($c, calls => $calls, event => 1e6));
    if (grep { !defined $_->[0] } @res) { print STDERR "FAILED $c->{name}\n"; $failed++; next }
    my @stack = ('(unhooked)');
    my (%self, %count, @order);
    my $since = 'start';
    for my $i (0 .. $#ev + 1) {
        my $top = @stack > 1 ? $stack[-1] : "(unhooked)\tsince $since";
        push @order, $top unless exists $self{$top};
        $self{$top} += $res[$i + 1][0] - $res[$i][0];
        last if $i > $#ev;
        my ($kind, $resource, $label) = @{ $ev[$i] };
        if ($kind eq 'before') { push @stack, "$resource\t$label"; $count{ $stack[-1] }++ }
        else                   { pop @stack if @stack > 1 }
        $since = "$resource $label";
    }
    for (@order) {
        my ($resource, $label) = /\t/ ? split /\t/ : ($_, '-');
        print join("\t", $c->{name}, $resource, $label, $count{$_} // 1, M($self{$_})), "\n";
    }
}
exit($failed ? 1 : 0);
