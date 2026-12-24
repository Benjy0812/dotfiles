# First in conf.d: the files after it look for tools that brew installed.
for brew in /opt/homebrew/bin/brew /usr/local/bin/brew
    if test -x $brew
        $brew shellenv fish | source
        break
    end
end
set -e brew
