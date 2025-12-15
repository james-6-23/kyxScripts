#!/bin/bash

# ================= ⚙️ 配置中心 =================
# 单个结算账号的目标项目数
# (脚本会自动检测 Google 限制，一旦报错会自动停止当前账号并切换)
TARGET_LOAD=3
# ===============================================

# --- 🎨 颜色定义 ---
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
WHITE='\033[1;37m'
NC='\033[0m' # No Color

# --- 📝 日志系统 ---
get_time() { date '+%H:%M:%S'; }

# 格式化输出：标签用英文，保持对齐
function log_info()    { echo -e "$(get_time) ${WHITE}[INFO]${NC}       | $1"; }
function log_check()   { echo -e "$(get_time) ${WHITE}[CHECK]${NC}      | $1"; }
function log_action()  { echo -e "$(get_time) ${WHITE}[ACTION]${NC}     | $1"; }
function log_warn()    { echo -e "$(get_time) ${YELLOW}[WARN]${NC}       | $1"; }
function log_err()     { echo -e "$(get_time) ${RED}[ERROR]${NC}      | $1"; }
# 成功状态显示为绿色 [SUCCESSFUL]
function log_success() { echo -e "$(get_time) ${GREEN}[SUCCESSFUL]${NC} | $1"; }

function log_divider() { echo "------------------------------------------------------"; }

echo "======================================================"
echo "    Google Cloud Smart Billing Scheduler (v6.3 CN)"
echo "======================================================"

# --- Phase 1: Resource Scanning ---
log_info "正在扫描云端资源..."

# 1. 获取资源列表
IFS=$'\n' read -d '' -r -a valid_accounts < <(gcloud billing accounts list --filter="open=true" --format="value(ACCOUNT_ID)")
IFS=$'\n' read -d '' -r -a closed_accounts < <(gcloud billing accounts list --filter="open=false" --format="value(ACCOUNT_ID)")
IFS=$'\n' read -d '' -r -a all_projects < <(gcloud projects list --filter="lifecycleState:ACTIVE" --format="value(projectId)")

count_acc=${#valid_accounts[@]}
count_proj=${#all_projects[@]}

echo ""
echo -e "${WHITE} Resource Dashboard (资源看板)${NC}"
echo "   ├── 待分配项目数 : $count_proj"
echo "   └── 可用结算账号 : $count_acc"
echo ""

if [ "$count_acc" -eq 0 ]; then
    log_err "未发现有效的结算账号，程序退出。"
    exit 1
fi

log_divider

# --- Phase 2: Building Queue ---
log_check "正在审计项目绑定状态..."
declare -a TASK_QUEUE=()
declare -A PROJ_STATUS_MAP

# 检查失效账号
for bad_acc in "${closed_accounts[@]}"; do
    projs=$(gcloud billing projects list --billing-account="$bad_acc" --format="value(projectId)")
    if [ -n "$projs" ]; then
        for p in $projs; do
            log_warn "异常绑定发现: [$p] -> 已停用账号 (加入修复队列)"
            TASK_QUEUE+=("$p")
            PROJ_STATUS_MAP["$p"]="rescue"
        done
    fi
done

# 检查有效账号
for good_acc in "${valid_accounts[@]}"; do
    projs=$(gcloud billing projects list --billing-account="$good_acc" --format="value(projectId)")
    if [ -n "$projs" ]; then
        for p in $projs; do
            PROJ_STATUS_MAP["$p"]="safe"
        done
    fi
done

# 找出无主项目
for p in "${all_projects[@]}"; do
    state=${PROJ_STATUS_MAP["$p"]}
    if [[ "$state" != "rescue" && "$state" != "safe" ]]; then
        TASK_QUEUE+=("$p")
    fi
done

queue_count=${#TASK_QUEUE[@]}
log_info "审计完成。需处理项目总数: $queue_count"

if [ $queue_count -eq 0 ]; then
    log_success "所有项目状态健康，无需操作。"
    exit 0
fi

log_divider

# --- Phase 3: Adaptive Allocation ---
log_info "开始分配 (已启用智能熔断机制)..."

queue_index=0

for acc_id in "${valid_accounts[@]}"; do
    if [ $queue_index -ge $queue_count ]; then
        break
    fi

    # 1. 获取当前负载
    current_projs=$(gcloud billing projects list --billing-account="$acc_id" --format="value(projectId)")
    if [ -z "$current_projs" ]; then
        current_load=0
    else
        current_load=$(echo "$current_projs" | wc -l)
    fi

    log_info "账号 [$acc_id] 当前负载: $current_load"

    # 2. 循环尝试填入
    while [ $current_load -lt $TARGET_LOAD ]; do
        
        if [ $queue_index -ge $queue_count ]; then
            break
        fi

        target_proj="${TASK_QUEUE[$queue_index]}"
        
        log_action "正在绑定 [$target_proj] -> [$acc_id]"
        
        output=$(gcloud billing projects link "$target_proj" --billing-account "$acc_id" 2>&1)
        status=$?

        if [ $status -eq 0 ]; then
            log_success "   绑定成功"
            current_load=$((current_load + 1))
            queue_index=$((queue_index + 1))
        else
            # --- 错误检测逻辑 ---
            if [[ "$output" == *"limit"* ]] || [[ "$output" == *"quota"* ]] || [[ "$output" == *"maximum"* ]] || [[ "$output" == *"上限"* ]]; then
                log_warn "   触达上限: 该账号配额已满。"
                log_warn "   触发熔断: 正在切换至下一个账号..."
                break 
            else
                log_err "   未知错误: $output"
                queue_index=$((queue_index + 1)) 
            fi
        fi
    done
    
    log_divider
done

# --- Summary ---
echo "======================================================"
if [ $queue_index -lt $queue_count ]; then
    remaining=$((queue_count - queue_index))
    # 配额不足属于 WARN 级别
    log_warn "任务暂停：所有可用账号均已达到 Google 配额上限。"
    log_warn "剩余未分配项目：$remaining 个 (建议申请提升配额)"
else
    log_success "任务完成！所有项目已成功分配。"
fi
echo "======================================================"
