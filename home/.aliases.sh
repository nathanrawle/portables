# utilities: shell
alias cd-='cd -' # for times when `pushdminus` might be unset

if [[ $(uname -s) == 'Darwin' ]]; then
  alias c=clipcopy
  alias v=clippaste
  alias V='clippaste |'
fi

alias g=egrep
alias gi='egrep -i'
alias qg='egrep -q'
alias h=head
alias t=tail
alias l='ls -lAh'
alias f='t -F'
alias follow='f'
alias hist=history
alias rnsort='sort -rn'

alias reshell='exec $SHELL'
alias :q=exit

# Shared daemon hooks inherit another terminal's environment.
alias codex='~/.local/bin/codex-tmux'

# utilities: python
alias wp='which python'

# git overrides
alias gP='git push'
alias gp='git pull'
alias gs='git switch'
alias gsc='git switch -c'
alias gs-='git switch -'
alias gsm='git switch main'
alias glgo='git log --stat --oneline'

# dbt
_serve_dbtdocs() {
  local log="/tmp/dbt-docs-serve-$(date -I)"
  nohup dbt docs serve < /dev/null > "$log" 2>&1 &
  printf 'Launching dbt docs in the background. Check %s for errors.\n' "$log"
}
alias serve-dbtdocs='_serve_dbtdocs'
alias killdocs='pkill -a -f dbt\ docs\ serve'

# gcloud auth
alias gauth='gcloud auth'

# gcloud config
alias gconf='gcloud config'
alias gcfg='gcloud config list'
alias gconfs='gcloud config configurations'
alias gcfgs='gcloud config configurations list'

# gcloud compute engine
alias gce='gcloud compute'
alias gcia='gcloud compute instances start'
alias gcio='gcloud compute instances stop'
alias gssh='gcloud beta compute ssh'

# task/time warrior
alias todo='task add'
alias tasks='task list'

alias tw=timew
alias twd='timew day'
alias twyd='timew day :yesterday'
alias tww='timew week'
alias twlw='timew week :lastweek'
alias twm='timew month'
alias twlm='timew month :lastmonth'
alias tws='timew summary :ids'
alias twsw='timew summary :ids :week'
alias twslw='timew summary :ids :lastweek'
alias twslm='timew summary :ids :lastmonth'
alias twa='timew start'
alias twx='timew cancel'
alias two='timew stop'
alias twc='timew continue'
alias twt='timew track'
alias twmv='timew move'

# terraform
alias tf='terraform'
alias tfi='tf init'
alias tfo='tf output'
alias tfp='tf plan'
alias tfa='tf apply'
alias tfv='tf validate'
alias tfc='tf console'
alias tfmt='tf fmt'
alias tffmt=tfmt

alias pycal='python -m calendar'

alias nvim-ks='NVIM_APPNAME="nvim-ks" nvim'
alias lzvim='NVIM_APPNAME="nvim-lz" nvim'

alias monty='source ~/.local/share/venvs/monty/.venv/bin/activate'
alias py=' ~/.local/share/venvs/monty/.venv/bin/python'
alias bpy='~/.local/share/venvs/monty/.venv/bin/bpython'
alias ipy='~/.local/share/venvs/monty/.venv/bin/ipython'
alias lzg='lazygit'
alias gPt='git push --tags'

[[ -s ~/Code/pportables/aliases.bash ]] && . ~/Code/pportables/aliases.bash
