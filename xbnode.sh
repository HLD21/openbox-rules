#!/usr/bin/env bash

TARGET_IMAGE_REPO="ghcr.io/cedar2025/xboard-node"

print_menu() {
  echo
  echo "================ XBNode 管理菜单 ================"
  echo "1) Docker 检测与安装"
  echo "2) 安装 Xbnode"
  echo "3) 容器管理"
  echo "4) 镜像管理"
  echo "5) 卸载 Docker"
  echo "0) 退出"
  echo "================================================"
}

wait_for_enter() {
  printf "操作完成后，按回车键返回主菜单..."
  if [ -r /dev/tty ]; then
    IFS= read -r _ </dev/tty
  else
    IFS= read -r _
  fi
}

prompt_read() {
  prompt_text="$1"
  var_name="$2"
  printf "%s" "$prompt_text"
  if [ -r /dev/tty ]; then
    IFS= read -r "$var_name" </dev/tty
  else
    IFS= read -r "$var_name"
  fi
}

run_privileged() {
  if [ "$(id -u)" -eq 0 ]; then
    "$@"
  else
    sudo "$@"
  fi
}

print_scope_notice() {
  echo "提示：仅列出 xbnode 相关容器和镜像。"
}

print_install_process() {
  echo "安装过程信息："
  echo "1) 目标镜像：ghcr.io/cedar2025/xboard-node:latest"
  echo "2) 当前 Docker Context：$(docker context show 2>/dev/null)"
  echo "3) 当前 DOCKER_HOST：${DOCKER_HOST:-未设置}"
  echo "4) 当前相关镜像列表："
  docker images ghcr.io/cedar2025/xboard-node
  echo "5) 当前相关容器列表："
  docker ps -a --filter "ancestor=ghcr.io/cedar2025/xboard-node" --format 'table {{.ID}}\t{{.Image}}\t{{.Status}}\t{{.Names}}'
}

require_docker() {
  if ! command -v docker >/dev/null 2>&1; then
    echo "未检测到 Docker，正在为您自动安装，请稍候..."
    if ! curl -sSL https://get.docker.com | bash; then
      echo "Docker 安装失败，请检查网络环境或系统权限后重试。"
      return 1
    fi
  fi

  if ! command -v docker >/dev/null 2>&1; then
    echo "Docker 仍不可用，请先手动安装 Docker 后再继续。"
    return 1
  fi

  echo "您系统已经安装了 Docker，可以进行下一步操作。"
  return 0
}

install_xbnode() {
  if ! require_docker; then
    return 1
  fi

  prompt_read "请输入 xboard 面板 API 地址（如 https://api.xboard.com）: " api_host
  if [ -z "$api_host" ]; then
    echo "API 地址不能为空。"
    return 1
  fi

  prompt_read "请输入 xboard 面板 API Token: " api_key
  if [ -z "$api_key" ]; then
    echo "API Token 不能为空。"
    return 1
  fi

  prompt_read "请输入 xboard 面板 Node ID: " node_id
  if [ -z "$node_id" ]; then
    echo "Node ID 不能为空。"
    return 1
  fi

  case "$node_id" in
    *[!0-9]*)
      echo "Node ID 只能为数字。"
      return 1
      ;;
  esac

  echo "已接收参数，开始安装 Xbnode..."
  echo "即将执行安装命令："
  echo "docker run -d --restart=always --network=host -e apiHost=<输入地址> -e apiKey=<输入Token> -e nodeID=<输入NodeID> ghcr.io/cedar2025/xboard-node:latest"
  run_output="$(docker run -d --restart=always --network=host \
    -e apiHost="$api_host" \
    -e apiKey="$api_key" \
    -e nodeID="$node_id" \
    ghcr.io/cedar2025/xboard-node:latest 2>&1)"
  run_exit_code=$?

  if [ $run_exit_code -ne 0 ]; then
    echo "Xbnode 安装失败，Docker 返回如下信息："
    echo "$run_output"
    print_install_process
    return 1
  fi

  container_id="$(printf "%s\n" "$run_output" | tail -n 1 | tr -d '\r')"
  if [ -z "$container_id" ]; then
    echo "安装命令已执行，但未获取到容器 ID，请手动执行以下命令排查："
    echo "docker ps -a"
    print_install_process
    return 1
  fi

  if ! docker inspect "$container_id" >/dev/null 2>&1; then
    echo "安装命令返回成功，但未在当前 Docker 实例中找到容器。"
    echo "请检查是否切换了 Docker Context（docker context ls）或远程 Docker 环境（DOCKER_HOST）。"
    print_install_process
    return 1
  fi

  echo "Xbnode 安装成功。容器 ID: $container_id"
  print_install_process
  echo "可执行以下命令确认："
  echo "docker ps -a --filter id=$container_id"
  echo "docker images ghcr.io/cedar2025/xboard-node:latest"
}

list_target_containers() {
  echo "以下是 $TARGET_IMAGE_REPO 相关容器："
  docker ps -a --filter "ancestor=$TARGET_IMAGE_REPO" --format 'table {{.ID}}\t{{.Image}}\t{{.Status}}\t{{.Names}}'
}

list_target_images() {
  echo "以下是 $TARGET_IMAGE_REPO 相关镜像："
  docker images "$TARGET_IMAGE_REPO"
}

ensure_target_container() {
  container_id="$1"
  if ! docker ps -a --format '{{.ID}}' | grep -q "^$container_id"; then
    echo "未找到该容器 ID。"
    return 1
  fi

  container_image="$(docker inspect -f '{{.Config.Image}}' "$container_id" 2>/dev/null)"
  case "$container_image" in
    "$TARGET_IMAGE_REPO"|"$TARGET_IMAGE_REPO":*)
      return 0
      ;;
    *)
      echo "该容器不属于 $TARGET_IMAGE_REPO，脚本不允许管理。"
      return 1
      ;;
  esac
}

restart_target_container() {
  prompt_read "请输入要重启的容器 ID: " container_id
  if [ -z "$container_id" ]; then
    echo "容器 ID 不能为空。"
    return 1
  fi

  if ! ensure_target_container "$container_id"; then
    return 1
  fi

  if docker restart "$container_id"; then
    echo "容器重启成功。"
  else
    echo "容器重启失败，请确认容器状态后重试。"
    return 1
  fi
}

stop_target_container() {
  prompt_read "请输入要停止的容器 ID: " container_id
  if [ -z "$container_id" ]; then
    echo "容器 ID 不能为空。"
    return 1
  fi

  if ! ensure_target_container "$container_id"; then
    return 1
  fi

  if docker stop "$container_id"; then
    echo "容器停止成功。"
  else
    echo "容器停止失败，请确认容器状态后重试。"
    return 1
  fi
}

remove_target_container() {
  prompt_read "请输入要删除的容器 ID: " container_id
  if [ -z "$container_id" ]; then
    echo "容器 ID 不能为空。"
    return 1
  fi

  if ! ensure_target_container "$container_id"; then
    return 1
  fi

  if docker rm -f "$container_id"; then
    echo "容器删除成功。"
  else
    echo "容器删除失败，请确认容器状态后重试。"
    return 1
  fi
}

remove_target_image() {
  prompt_read "请输入要删除的镜像 ID: " image_id
  if [ -z "$image_id" ]; then
    echo "镜像 ID 不能为空。"
    return 1
  fi

  if ! docker images "$TARGET_IMAGE_REPO" --format '{{.ID}}' | grep -q "^$image_id"; then
    echo "未找到该镜像 ID，或该镜像不属于 $TARGET_IMAGE_REPO。"
    return 1
  fi

  if docker rmi -f "$image_id"; then
    echo "镜像删除成功。"
  else
    echo "镜像删除失败，请确认镜像是否被容器占用。"
    return 1
  fi
}

view_target_container_logs() {
  prompt_read "请输入要查看日志的容器 ID: " container_id
  if [ -z "$container_id" ]; then
    echo "容器 ID 不能为空。"
    return 1
  fi

  if ! ensure_target_container "$container_id"; then
    return 1
  fi

  echo "以下为容器最近 200 行日志："
  docker logs --tail 200 "$container_id"
}

show_target_container_ports() {
  prompt_read "请输入要查询端口的容器 ID: " container_id
  if [ -z "$container_id" ]; then
    echo "容器 ID 不能为空。"
    return 1
  fi

  if ! ensure_target_container "$container_id"; then
    return 1
  fi

  log_ports="$(docker logs --tail 500 "$container_id" 2>/dev/null | grep -Eo 'port=[0-9]+' | sed 's/port=//' | sort -n | uniq)"
  if [ -n "$log_ports" ]; then
    ports_display="$(printf "%s\n" "$log_ports" | paste -sd ',' -)"
    echo "当前这个 xbnode 的端口号是: $ports_display"
    echo "请确保面板的节点端口号一致，否则节点可能无法上线。"
  else
    echo "未识别到端口号，请先确认节点日志中是否已出现 port=xxxx。"
  fi
}

container_management_menu() {
  if ! require_docker; then
    return 1
  fi

  while true; do
    echo
    echo "================ 容器管理 ================"
    print_scope_notice
    list_target_containers
    echo
    echo "1) 重启容器"
    echo "2) 停止容器"
    echo "3) 删除容器"
    echo "4) 容器日志"
    echo "5) 查询容器端口"
    echo "0) 返回上级菜单"
    echo "========================================="
    prompt_read "请选择容器功能 [0-5]: " container_choice
    case "$container_choice" in
      1) restart_target_container; wait_for_enter ;;
      2) stop_target_container; wait_for_enter ;;
      3) remove_target_container; wait_for_enter ;;
      4) view_target_container_logs; wait_for_enter ;;
      5) show_target_container_ports; wait_for_enter ;;
      0) return 0 ;;
      *)
        echo "无效选项，请输入 0-5。"
        wait_for_enter
        ;;
    esac
  done
}

image_management_menu() {
  if ! require_docker; then
    return 1
  fi

  while true; do
    echo
    echo "================ 镜像管理 ================"
    print_scope_notice
    list_target_images
    echo
    echo "1) 删除镜像"
    echo "0) 返回上级菜单"
    echo "========================================="
    prompt_read "请选择镜像功能 [0-1]: " image_choice
    case "$image_choice" in
      1) remove_target_image; wait_for_enter ;;
      0) return 0 ;;
      *)
        echo "无效选项，请输入 0-1。"
        wait_for_enter
        ;;
    esac
  done
}

uninstall_docker() {
  if ! command -v docker >/dev/null 2>&1; then
    echo "当前系统未检测到 Docker，无需卸载。"
    return 0
  fi

  echo "即将卸载 Docker 相关组件，并清理容器与镜像数据目录。"
  prompt_read "确认卸载请输入 YES: " confirm
  if [ "$confirm" != "YES" ]; then
    echo "已取消卸载。"
    return 1
  fi

  if command -v systemctl >/dev/null 2>&1; then
    run_privileged systemctl stop docker >/dev/null 2>&1 || true
    run_privileged systemctl disable docker >/dev/null 2>&1 || true
    run_privileged systemctl stop containerd >/dev/null 2>&1 || true
    run_privileged systemctl disable containerd >/dev/null 2>&1 || true
  fi

  if command -v apt-get >/dev/null 2>&1; then
    run_privileged apt-get remove -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin docker-ce-rootless-extras docker docker.io
    run_privileged apt-get purge -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin docker-ce-rootless-extras docker docker.io
    run_privileged apt-get autoremove -y
  elif command -v dnf >/dev/null 2>&1; then
    run_privileged dnf remove -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin docker-ce-rootless-extras docker docker-client docker-client-latest docker-common docker-latest docker-latest-logrotate docker-logrotate docker-engine
  elif command -v yum >/dev/null 2>&1; then
    run_privileged yum remove -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin docker-ce-rootless-extras docker docker-client docker-client-latest docker-common docker-latest docker-latest-logrotate docker-logrotate docker-engine
  elif command -v zypper >/dev/null 2>&1; then
    run_privileged zypper rm -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin docker-ce-rootless-extras docker docker-runc
  elif command -v pacman >/dev/null 2>&1; then
    run_privileged pacman -Rns --noconfirm docker docker-compose docker-buildx containerd runc
  else
    echo "未识别到支持的包管理器，请手动卸载 Docker。"
    return 1
  fi

  run_privileged rm -rf /var/lib/docker /var/lib/containerd /etc/docker

  if command -v docker >/dev/null 2>&1; then
    echo "Docker 卸载流程已执行，但系统仍检测到 docker 命令，请检查环境变量或手动清理。"
    return 1
  fi

  echo "Docker 已卸载完成。"
}

main() {
  while true; do
    print_menu
    prompt_read "请选择功能 [0-5]: " choice
    case "$choice" in
      1) require_docker; wait_for_enter ;;
      2) install_xbnode; wait_for_enter ;;
      3) container_management_menu ;;
      4) image_management_menu ;;
      5) uninstall_docker; wait_for_enter ;;
      0)
        echo "已退出。"
        exit 0
        ;;
      *)
        echo "无效选项，请输入 0-5。"
        wait_for_enter
        ;;
    esac
  done
}

main
