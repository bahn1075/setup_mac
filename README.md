# WSL 단계별 설정 안내

`wsl.sh`의 명령을 카테고리별로 정리했습니다. WSL Ubuntu 터미널에서 위에서 아래로 코드 블록을 하나씩 실행하세요. Windows 설정 단계는 별도로 표시했습니다. heredoc은 마지막 `ZSHRC` 줄까지 블록 전체를 복사하세요.

## 1. sudo 설정

비밀번호 없이 sudo를 사용하도록 설정합니다.

```sh
echo "$USER ALL=(ALL) NOPASSWD: ALL" | sudo tee "/etc/sudoers.d/$USER" > /dev/null
sudo chmod 440 "/etc/sudoers.d/$USER"
sudo visudo -c -f "/etc/sudoers.d/$USER"
```

설정을 확인합니다.

```sh
sudo -l
sudo cat "/etc/sudoers.d/$USER"
ls -la "/etc/sudoers.d/$USER"
sudo -n true && echo "패스워드 없이 sudo 가능" || echo "패스워드 필요"
```

## 4. Oh My Zsh 설치 (필수)

필수 도구 설치 후, Homebrew와 `.zshrc` 사용자 설정을 추가하기 전에 Oh My Zsh를 설치합니다. 이 안내에서는 Oh My Zsh 설치를 필수 단계로 진행합니다. 이미 설치된 환경은 재설치하지 않고 아래 확인 단계로 넘어가세요.

### 4-1. 설치

`--unattended` 옵션으로 설치 도중 셸이 전환되지 않도록 합니다.

```sh
sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)" "" --unattended
```

### 4-2. 설치 확인

아래 명령에서 `Oh My Zsh 설치 확인 완료`가 출력되는지 확인하세요.

```sh
test -f "${ZSH:-$HOME/.oh-my-zsh}/oh-my-zsh.sh" && echo "Oh My Zsh 설치 확인 완료"
```

### 4-3. 기본 셸 지정

기본 셸을 zsh로 지정합니다.

```sh
chsh -s "$(command -v zsh)"
```

### 4-4. 현재 터미널을 zsh로 전환

현재 터미널도 zsh로 전환합니다. 이후 명령은 zsh에서 실행하세요.

```sh
exec zsh
```

## 5. Homebrew 설치와 환경 설정

이미 설치되어 있다면 설치 명령은 생략하세요.

```zsh
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
```

`.zshrc`에 환경 설정을 기록하고 현재 셸에 적용합니다.

```zsh
zshrc_path="${ZDOTDIR:-$HOME}/.zshrc"
touch "$zshrc_path"
if ! grep -Fqx 'eval "$(/home/linuxbrew/.linuxbrew/bin/brew shellenv)"' "$zshrc_path"; then
  echo 'eval "$(/home/linuxbrew/.linuxbrew/bin/brew shellenv)"' >> "$zshrc_path"
fi
eval "$(/home/linuxbrew/.linuxbrew/bin/brew shellenv)"
if ! grep -Fqx 'export PATH="$HOME/.local/bin:$PATH"' "$zshrc_path"; then
  echo 'export PATH="$HOME/.local/bin:$PATH"' >> "$zshrc_path"
fi
export PATH="$HOME/.local/bin:$PATH"
```

`$HOME/.local/bin`은 Codex 등 사용자 계정으로 설치하는 실행 파일의 경로입니다. `.zshrc`에 기록해야 새 zsh 터미널에서도 사용할 수 있습니다.

## 6. Homebrew 패키지 설치

```zsh
brew install starship fastfetch k9s eza ripgrep zsh-patina kubectx superfile zsh-autosuggestions vim gh tree node lazyssh lazydocker helm jq btop bat uv bun --no-ask
```

### 7-4. GitHub 로그인

`gh` 설치 후 로그인과 Git 사용자 정보를 설정합니다.

```zsh
gh auth login

git config --global user.name "cozy"
git config --global user.email bahn1075@gmail.com
```

## 8. Starship 프롬프트

기존 `starship.toml`이 있으면 아래 다운로드가 덮어씁니다.

```zsh
mkdir -p "$HOME/.config"
curl -fL -o "$HOME/.config/starship.toml" https://raw.githubusercontent.com/bahn1075/el_init/ubuntu/starship.toml
zshrc_path="${ZDOTDIR:-$HOME}/.zshrc"
if ! grep -Fqx 'eval "$(starship init zsh)"' "$zshrc_path"; then
  echo 'eval "$(starship init zsh)"' >> "$zshrc_path"
fi
```

## 10. eza를 ls로 사용

```zsh
zshrc_path="${ZDOTDIR:-$HOME}/.zshrc"
touch "$zshrc_path"
if ! grep -Fq '# >>> WSL eza >>>' "$zshrc_path"; then
  cat >> "$zshrc_path" <<'ZSHRC'

# >>> WSL eza >>>
alias ls="eza --icons --git --level=2 --time-style='+%m/%d %H:%M' --git-repos --total-size --group-directories-first --sort=time"
# <<< WSL eza <<<
ZSHRC
fi
```

## 11. 시작 화면: fastfetch와 로고

fastfetch를 추가합니다.

```zsh
zshrc_path="${ZDOTDIR:-$HOME}/.zshrc"
if ! grep -Fqx 'fastfetch' "$zshrc_path"; then
  echo 'fastfetch' >> "$zshrc_path"
fi
```

로고는 원하는 경우 추가합니다. 매번 `npx`가 실행되므로 터미널 시작이 느려질 수 있습니다.

```zsh
zshrc_path="${ZDOTDIR:-$HOME}/.zshrc"
if ! grep -Fqx 'npx oh-my-logo "MY WSL" fire --filled --block-font chrome --letter-spacing 2' "$zshrc_path"; then
  echo 'npx oh-my-logo "MY WSL" fire --filled --block-font chrome --letter-spacing 2' >> "$zshrc_path"
fi
```

## 12. 자동 제안과 patina 구문 강조

기존 `.zshrc`에 `zsh-syntax-highlighting` 로딩이 있으면 제거하세요. 마커 없이 추가했던 autosuggestions/patina 설정도 중복되지 않게 정리합니다. 이 블록은 다른 `.zshrc` 설정을 추가한 뒤 마지막에 실행하세요.

```zsh
zshrc_path="${ZDOTDIR:-$HOME}/.zshrc"
touch "$zshrc_path"
if ! grep -Fq '# >>> WSL zsh extensions >>>' "$zshrc_path"; then
  cat >> "$zshrc_path" <<'ZSHRC'

# >>> WSL zsh extensions >>>
source "$(brew --prefix)/share/zsh-autosuggestions/zsh-autosuggestions.zsh"
eval "$("$(brew --prefix)/bin/zsh-patina" activate)"
# <<< WSL zsh extensions <<<
ZSHRC
fi
```

문법 검사에 성공하면 현재 터미널에 적용합니다.

```zsh
zsh -n "${ZDOTDIR:-$HOME}/.zshrc" && source "${ZDOTDIR:-$HOME}/.zshrc"
```

아이콘, 색상, 자동 제안을 확인합니다. 이전 명령의 앞부분을 입력하면 흐린 제안이 나오며 `→`로 수락합니다.

```zsh
eza --icons
echo "hello"
```
