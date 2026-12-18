#!/usr/bin/env bash

# Own converter and runtime (2026-12): the Elle files now come from the Elle converter's own XSL (converter/elle),
# not from the Goose output translated as said below, and the runtime class files in workelle J2SEForElleLibraryElleM are
# Elle source (the Goose route that first made them is retired: planned_language_build/elle/retired_goose_route).
# Checks the Elle files the Elle converter generated (Kit's build-cygwin.sh structure). The files were once the Goose converter's
# output translated to Elle, so a project is one program like Goose: the runtime (allbinary_elle.c, allbinary_java.le and
# the class files), the Elle of the dependencies (META-INF/elle/src of their jars) and this project are one tree
# (ElleProgramGenerator reads the folders in that order, a later file replacing an earlier one of the same path, as a cp -R
# of them would; nothing is copied or deleted) and ElleProgramGenerator writes jprogram.le (external fn declarations of
# allbinary_elle.c, class id constants, every file, method dispatchers, field accessors, jisa, jclassname, the entry main
# running every static initializer, and stubs for members of classes of dependencies Maven does not add, which are
# reported). The check:
# - ElleProgramGenerator: a missing class, an unresolved member (method, field, inherited or unqualified name), a function
#   no file and not the C part defines, or a function defined twice fails,
# - gcc compiles the C part (allbinary_elle.c), ellec (acquitelol/elle, built in WSL Ubuntu with Rust nightly, QBE backend)
#   compiles the program (an undefined variable or function, a wrong argument count, a syntax error fail; QBE checks its
#   IR) and links it with the C object and libm (an undefined function fails),
# - the program runs: every static initializer in class order; one that leaves a Java exception is reported ("Elle static
#   initializer X left exception E") and reset, the run goes on.
# - Elle integration s1 (2026-12-14, Kit s1 / Hare s1 / Never s1 / Sunder s1 / ASM / C3 / Teal check standard): the
#   generator prints "Elle static initializers to run: N" and a key line with a random key per generation; the last two
#   non-empty lines of the run (CR stripped, copied back by elle_wsl_check.sh) must be exactly that key line and "Elle
#   static initializers run: N (K left an exception)" with K = the exception reports printed (a fake count line printed by
#   converted code, a crash, a timeout, a nonzero exit or System.exit in an initializer fails). The generator's exit
#   status is checked, no retries, no sed/awk.
# - Elle integration s1 (Kit s1 / Hare s1 large-program precedent): a program over ElleProgramGenerator's split size (8 MB,
#   ELLE_SPLIT_BYTES / ELLE_PART_BYTES override) is written as the run program (main and what it reaches: compiled, linked
#   and run as above) + check parts jcheckN.le (every other function with the external fn declarations it needs, ellec -c),
#   N in jcheck.count; the WSL half compiles every part first, a failing part fails the module.
# gcc, ellec and the program run in WSL (wsl.exe -d Ubuntu-26.04, elle_wsl_check.sh); the generator runs here (Windows
# Java).
# This project's sources are written to <output>/src.
# Arguments: source_dir output_dir object_dir dependency_dir runtime_dir compiler "flags" artifactId fail_on_error

set -uo pipefail

export PATH="/usr/local/bin:/usr/bin:/bin:$PATH"
export LC_ALL=C

source_dir="$(cygpath -u "$1")"
output_dir="$(cygpath -u "$2")"
object_dir="$(cygpath -u "$3")"
dependency_dir="$(cygpath -u "$4")"
runtime_dir="$(cygpath -u "$5")"
# The ellec executable inside WSL (a Linux path, used as it is)
compiler="$6"
read -r -a compiler_flags <<< "$7"
artifact="$8"
fail_on_error="${9:-true}"
generator="G:/mnt/bc/mydev/work/allbinary_src/JavaAsXmlToLanguageLibraryM/src/main/java/org/allbinary/converter/elle/ElleProgramGenerator.java"
# ELLE_WSL_CHECK: another WSL half (a WSL path; the probes of a new check use it), else the live one
wsl_check="${ELLE_WSL_CHECK:-/mnt/g/mnt/bc/mydev/work/allbinary_src/JavaAsXmlToLanguageLibraryM/planned_language_build/elle/elle_wsl_check.sh}"
wsl="/cygdrive/c/Windows/System32/wsl.exe"
distribution="${ELLE_WSL_DISTRIBUTION:-Ubuntu-26.04}"
# Elle Tier 2 filterfix (2026-12-17, Kit filterfix / Mojo s4 / Hack s1 pattern): WSL runs on the remote Windows PC fudd1 (this
# computer has no WSL). ELLE_WSL_HOST (default fudd1) selects the transport of the same WSL call: elle_wsl_remote.sh
# (ELLE_WSL_REMOTE overrides) copies the WSL half and the inputs to fudd1 C:/allbinary_remote/elle/... with scp, runs the call
# there through ssh + wsl.exe and copies ellec.log and run.out back, with the remote exit status (a lost connection or an
# unreachable host fails); ELLE_WSL_HOST=local runs this computer's wsl.exe as before
wsl_host="${ELLE_WSL_HOST:-fudd1}"
wsl_remote="$(cygpath -u "${ELLE_WSL_REMOTE:-G:/mnt/bc/mydev/work/allbinary_src/JavaAsXmlToLanguageLibraryM/planned_language_build/elle/elle_wsl_remote.sh}")"

if [ ! -d "$source_dir" ]; then
    echo "No Elle sources: $source_dir"
    exit 0
fi

mkdir -p "$output_dir/src" "$output_dir/modules/$artifact" "$object_dir"
cp -R "$source_dir/." "$output_dir/src/"
# The sources again under modules/<artifactId>: all dependency jars are unpacked into one folder, so a class two modules
# have (a platform variant and its No*/Null*/None* stub) is only told apart there
cp -R "$source_dir/." "$output_dir/modules/$artifact/"
echo "Elle files: $(find "$source_dir" -type f -name '*.le' | wc -l)"

# The folders of the program in order (a later folder's file replaces an earlier one's of the same path)
folders=("$(cygpath -m "$runtime_dir")")
if [ -d "$dependency_dir/src" ]; then
    folders+=("$(cygpath -m "$dependency_dir/src")")
fi
# A file more dependency modules have: the one of a module that is not a No*/Null*/None* stub, else the one with more
# functions (a superset satisfies code written against the smaller one), as for Goose
if [ -d "$dependency_dir/modules" ]; then
    perl -e '
        use strict;
        my ($modules, $list, $modules_windows) = @ARGV;
        open(LIST, ">", $list) or die "can not write $list";
        my %candidates;
        opendir(my $dir, $modules) or exit 0;
        my @names = sort grep { !/^\./ && -d "$modules/$_" } readdir($dir);
        closedir($dir);
        for my $module (@names) {
            my @stack = ("");
            while (@stack) {
                my $relative = shift @stack;
                my $path = $relative eq "" ? "$modules/$module" : "$modules/$module/$relative";
                if (-d $path) {
                    opendir(my $sub, $path) or next;
                    push @stack, map { $relative eq "" ? $_ : "$relative/$_" } grep { !/^\./ } readdir($sub);
                    closedir($sub);
                } elsif ($relative =~ /\.le$/) {
                    push @{$candidates{$relative}}, $module;
                }
            }
        }
        sub stub { return $_[0] =~ /^(No|Null|None)[A-Z]/ ? 1 : 0; }
        sub members {
            my ($file) = @_;
            open(my $in, "<", $file) or return 0;
            my $count = 0;
            # Elle functions are "fn name(" (Tier 3 2026-12-09: this counted Kit\x27s "function " lines, so every count was 0
            # and the first module won instead of the superset, unlike Kit)
            while (my $line = <$in>) { $count++ if $line =~ /^fn /; }
            close($in);
            return $count;
        }
        for my $relative (sort keys %candidates) {
            my @list = @{$candidates{$relative}};
            next if @list < 2;
            my $best = $list[0];
            for my $module (@list[1..$#list]) {
                my ($a, $b) = (stub($best), stub($module));
                if ($a != $b) {
                    $best = $module if $a;
                } elsif (members("$modules/$module/$relative") > members("$modules/$best/$relative")) {
                    $best = $module;
                }
            }
            print "Elle duplicate file $relative: using $best (of @list)\n";
            print LIST "$relative\t$modules_windows/$best/$relative\n";
        }
        close(LIST);
    ' "$dependency_dir/modules" "$object_dir/duplicates.txt" "$(cygpath -m "$dependency_dir/modules")"
    folders+=("-filelist=$(cygpath -m "$object_dir/duplicates.txt")")
fi
folders+=("$(cygpath -m "$source_dir")")

# Elle integration s1 (Kit s1 / Hare s1 / Never s1 / Sunder s1 / ASM s1 / C3 / Teal check standard): the generator's exit
# status is its own (not a pipe stage's), its output CR-stripped; it prints "Elle static initializers to run: N" and "Elle
# static initializers key: R" (R random per generation)
: > "$object_dir/generator.out"
java -Xmx2g "$generator" "-program=$(cygpath -m "$object_dir/jprogram.le")" -clinits "${folders[@]}" > "$object_dir/generator.out" 2>&1
generator_status=$?
generated="$(tr -d '\r' < "$object_dir/generator.out")"
if [ "$generator_status" != "0" ]; then
    echo "$generated" | tail -40
    echo "Elle generator failed: exit $generator_status"
    echo "Elle build failed: $artifact" >&2
    exit 1
fi
echo "$generated" | grep -v '^Elle program: same name interface'
to_run="$(echo "$generated" | grep -E '^Elle static initializers to run: [0-9]+$' | grep -o -E '[0-9]+$')"
key_line="$(echo "$generated" | grep -E '^Elle static initializers key: [0-9a-f]+$' | head -1)"
if [ -z "$to_run" ] || [ -z "$key_line" ]; then
    echo "Elle generator printed no to-run/key line"
    echo "Elle build failed: $artifact" >&2
    exit 1
fi
cp "$runtime_dir/allbinary_elle.c" "$object_dir/allbinary_elle.c"
# The classes the program has, so an optional dependency adder adds only classes no file defines
grep -h -o -E "^// j(class|interface) [A-Za-z0-9_]+" "$object_dir/jprogram.le" | grep -o -E '[A-Za-z0-9_]+$' | sort -u > "$object_dir/defined.txt"

# gcc, ellec and the run in WSL: the object dir as a WSL path (G:/x -> /mnt/g/x)
windows_object_dir="$(cygpath -m "$object_dir")"
drive="$(echo "${windows_object_dir:0:1}" | tr 'A-Z' 'a-z')"
wsl_object_dir="/mnt/$drive${windows_object_dir:2}"
# ELLE_RUN_TIMEOUT / ELLE_COMPILE_TIMEOUT (seconds, defaults 300 / 900 in the WSL half) reach WSL through WSLENV when set
if [ -n "${ELLE_RUN_TIMEOUT:-}" ]; then
    export WSLENV="ELLE_RUN_TIMEOUT/u${WSLENV:+:$WSLENV}"
fi
if [ -n "${ELLE_COMPILE_TIMEOUT:-}" ]; then
    export WSLENV="ELLE_COMPILE_TIMEOUT/u${WSLENV:+:$WSLENV}"
fi
# The run output the WSL half copies back (emptied first: an old one never counts)
: > "$object_dir/run.out"
# A bounded wait: a WSL that stops answering (its VM restarted) fails the module instead of blocking the build
if [ "$wsl_host" = "local" ]; then
    timeout -k 30 "${ELLE_WSL_TIMEOUT:-1800}" "$wsl" -d "$distribution" -- bash "$wsl_check" "$wsl_object_dir" "$artifact" "$compiler" "${compiler_flags[@]}" > "$object_dir/wsl.out" 2>&1
    status=$?
else
    timeout -k 30 "${ELLE_WSL_TIMEOUT:-1800}" bash "$wsl_remote" "$distribution" "$wsl_check" "$wsl_object_dir" "$artifact" "$compiler" "${compiler_flags[@]}" < /dev/null > "$object_dir/wsl.out" 2>&1
    status=$?
fi
tr -d '\000' < "$object_dir/wsl.out" | tr -d '\r' | grep -v -i -E 'hyper-v|mirrored|dns tunn|^wsl:|Falling back to NAT'
errors=0
if [ "$status" != "0" ]; then
    errors=$((errors + 1))
else
    # The last two non-empty run lines (CR stripped) must be exactly this generation's key line and
    # "Elle static initializers run: N (K left an exception)" with the generator's N and K = the exception reports printed
    tr -d '\r' < "$object_dir/run.out" | grep -v -E '^[[:space:]]*$' > "$object_dir/run.lines"
    reports="$(grep -c -E '^Elle static initializer .* left exception ' "$object_dir/run.lines")"
    last_line="$(tail -1 "$object_dir/run.lines")"
    before_last="$(tail -2 "$object_dir/run.lines" | head -1)"
    expected="Elle static initializers run: $to_run ($reports left an exception)"
    if [ "$(wc -l < "$object_dir/run.lines")" -lt 2 ]; then
        echo "Elle the run printed fewer than two lines"
        errors=$((errors + 1))
    elif [ "$last_line" != "$expected" ]; then
        echo "Elle the last run line is not \"$expected\": \"$last_line\""
        errors=$((errors + 1))
    elif [ "$before_last" != "$key_line" ]; then
        echo "Elle the line before the count line is not this build's key line: \"$before_last\""
        errors=$((errors + 1))
    else
        echo "Elle run checked: $to_run static initializers, $reports left an exception, key line ok"
    fi
fi
# A class no file of the program defines (an optional dependency of a dependency or a Java library class the runtime
# does not have), a member the program does not have, or a function defined twice: the module fails, so the dependency is
# added or the converter is fixed
stubbed="$(echo "$generated" | grep -c -E '^Elle (missing class|unresolved|duplicate):')"
errors=$((errors + stubbed))
if [ "$errors" = "0" ]; then
    echo "Elle compiled: $artifact"
    exit 0
fi
echo "Elle errors: $errors (gcc/ellec/run exit $status, generator findings $stubbed)"
echo "Elle build failed: $artifact" >&2
if [ "$fail_on_error" = "true" ]; then
    exit 1
fi
exit 0
