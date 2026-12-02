# usage: perl with-timeout.pl <seconds> cmd...   runs cmd in its own process group, kills the whole group on timeout, exit 124
use POSIX qw(setsid);
my $t = shift @ARGV; my $pid = fork();
if ($pid == 0) { setsid(); exec @ARGV or die "exec: $!"; }
$SIG{ALRM} = sub { kill 'TERM', -$pid; select(undef,undef,undef,1); kill 'KILL', -$pid; waitpid($pid,0); exit 124 };
alarm $t; waitpid($pid, 0); exit($? >> 8 | ($? & 127 ? 128 + ($? & 127) : 0));
