#!/bin/bash

# ================= ⚙️ 配置中心 =================
# [重命名配置] 账号命名前缀 (用单引号包裹)
PREFIX_STR='Dev-trail-5$-'

# [绑定配置] 单个结算账号的目标项目数
TARGET_LOAD=5
# ===============================================

# --- 🎨 颜色定义 ---
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
WHITE='\033[1;37m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color

# --- 📝 日志辅助 ---
get_time() { date '+%H:%M:%S'; }
function log_header()  { echo -e "\n${CYAN}======================================================${NC}"; echo -e "${CYAN}    $1${NC}"; echo -e "${CYAN}======================================================${NC}\n"; }
function log_info()    { echo -e "$(get_time) ${WHITE}[INFO]${NC}       | $1"; }
function log_warn()    { echo -e "$(get_time) ${YELLOW}[WARN]${NC}       | $1"; }
function log_err()     { echo -e "$(get_time) ${RED}[ERROR]${NC}      | $1"; }
function log_success() { echo -e "$(get_time) ${GREEN}[SUCCESSFUL]${NC} | $1"; }

# ==============================================================================
# Phase 1: Interactive Rename (交互式重命名)
# ==============================================================================
log_header "阶段 1/2: 结算账户重命名 (Interactive Rename)"

# --- 1.1 展示与交互 ---
echo "📋 当前所有可用结算账户："
echo "-------------------------------------"
gcloud billing accounts list --filter="open=true" --format="table(ACCOUNT_ID,displayName)"
echo "-------------------------------------"
echo ""

declare -a EXCLUDE_LIST=()
read -p "是否需要排除某些账号不进行重命名？[y/N] (直接回车跳过): " need_exclude

if [[ "$need_exclude" =~ ^[Yy]$ ]]; then
    echo ""
    echo "请输入要排除的账号 ID（多个账号用空格分隔，输入完成后按回车）："
    echo "示例: 012345-6789AB-CDEF01 AABBCC-112233-445566"
    echo ""
    read -p "排除账号: " -a EXCLUDE_LIST

    if [ ${#EXCLUDE_LIST[@]} -gt 0 ]; then
        echo ""
        echo "✅ 已添加 ${#EXCLUDE_LIST[@]} 个排除账号："
        for exc_id in "${EXCLUDE_LIST[@]}"; do
            echo "   - $exc_id"
        done
    fi
fi

echo ""
log_info "正在计算增量编号..."

# --- 1.2 计算编号 ---
TOKEN=$(gcloud auth print-access-token)
max_num=0
existing_max=$(gcloud billing accounts list --format="value(displayName)" | grep -F "$PREFIX_STR" | awk -F'-' '{print $NF}' | sort -nr | head -n1)

if [[ -n "$existing_max" ]]; then
    max_num=$existing_max
    log_info "当前最大编号为: $max_num"
else
    log_info "未检测到现有编号，将从 1 开始。"
fi
next_num=$((max_num + 1))

# --- 1.3 执行重命名 ---
echo "-------------------------------------"
# 使用 process substitution 读取，确保变量在循环外可见（虽然这里next_num其实无所谓，但保持好习惯）
while IFS=$'\t' read -r account_id current_name; do

    # 检查排除
    is_excluded=false
    for exc_id in "${EXCLUDE_LIST[@]}"; do
        if [[ "$account_id" == "$exc_id" ]]; then
            is_excluded=true
            break
        fi
    done

    if [[ "$is_excluded" == true ]]; then
        echo "🚫 跳过: [$account_id] - [$current_name] (用户排除)"
        continue
    fi

    # 检查前缀
    if [[ "$current_name" == "$PREFIX_STR"* ]]; then
        echo "⏭️  跳过: [$current_name] (格式已符合)"
        continue
    fi

    # API 重命名
    new_name="${PREFIX_STR}${next_num}"
    echo -n "✏️  重命名 [$current_name] -> [$new_name] ... "
    
    response=$(curl -s -X PATCH \
        -H "Authorization: Bearer $TOKEN" \
        -H "Content-Type: application/json" \
        "https://cloudbilling.googleapis.com/v1/billingAccounts/$account_id?updateMask=displayName" \
        -d "{\"displayName\": \"$new_name\"}")

    if [[ $response == *"$new_name"* ]]; then
        echo -e "${GREEN}成功${NC}"
        next_num=$((next_num + 1))
    else
        echo -e "${RED}失败${NC}"
        echo "   详情: $response"
    fi

done < <(gcloud billing accounts list --filter="open=true" --format="value(ACCOUNT_ID,displayName)")

log_success "重命名阶段完成。"


# ==============================================================================
# Phase 2: Auto Link (智能绑定)
# ==============================================================================
log_header "阶段 2/2: 项目自动绑定 (Auto Binding)"

log_info "正在刷新云端资源数据..."

# --- 2.1 资源扫描 ---
IFS=$'\n' read -d '' -r -a valid_accounts < <(gcloud billing accounts list --filter="open=true" --format="value(ACCOUNT_ID)")
IFS=$'\n' read -d '' -r -a closed_accounts < <(gcloud billing accounts list --filter="open=false" --format="value(ACCOUNT_ID)")
IFS=$'\n' read -d '' -r -a all_projects < <(gcloud projects list --filter="lifecycleState:ACTIVE" --format="value(projectId)")

count_acc=${#valid_accounts[@]}
count_proj=${#all_projects[@]}

echo ""
echo -e "   └── 待分配项目数 : $count_proj"
echo -e "   └── 可用结算账号 : $count_acc"
echo ""

if [ "$count_acc" -eq 0 ]; then
    log_err "无可用结算账户，程序强制退出。"
    exit 1
fi

# --- 2.2 构建队列 ---
log_info "正在审计绑定状态..."
declare -a TASK_QUEUE=()
declare -A PROJ_STATUS_MAP

# 检查失效账号
for bad_acc in "${closed_accounts[@]}"; do
    projs=$(gcloud billing projects list --billing-account="$bad_acc" --format="value(projectId)")
    if [ -n "$projs" ]; then
        for p in $projs; do
            log_warn "发现坏账: [$p] (加入修复队列)"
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
log_info "待处理项目数: $queue_count"

if [ $queue_count -eq 0 ]; then
    log_success "所有项目状态健康，无需执行绑定操作。"
    echo "======================================================"
    echo "🎉 全部流程结束！"
    echo "======================================================"
    exit 0
fi

# --- 2.3 智能分配 ---
echo "------------------------------------------------------"
log_info "开始分配..."

queue_index=0

for acc_id in "${valid_accounts[@]}"; do
    if [ $queue_index -ge $queue_count ]; then
        break
    fi

    # 获取当前负载
    current_projs=$(gcloud billing projects list --billing-account="$acc_id" --format="value(projectId)")
    if [ -z "$current_projs" ]; then
        current_load=0
    else
        current_load=$(echo "$current_projs" | wc -l)
    fi

    log_info "账号 [$acc_id] 当前负载: $current_load / $TARGET_LOAD"

    # 循环填入
    while [ $current_load -lt $TARGET_LOAD ]; do
        
        if [ $queue_index -ge $queue_count ]; then
            break
        fi

        target_proj="${TASK_QUEUE[$queue_index]}"
        
        echo -e "$(get_time) ${WHITE}[ACTION]${NC}     | 正在绑定 [$target_proj] -> [$acc_id]"
        
        output=$(gcloud billing projects link "$target_proj" --billing-account "$acc_id" 2>&1)
        status=$?

        if [ $status -eq 0 ]; then
            echo -e "                 ${GREEN}└─ 成功${NC}"
            current_load=$((current_load + 1))
            queue_index=$((queue_index + 1))
        else
            if [[ "$output" == *"limit"* ]] || [[ "$output" == *"quota"* ]] || [[ "$output" == *"maximum"* ]] || [[ "$output" == *"上限"* ]]; then
                log_warn "   配额已满，触发熔断，切换账户..."
                break 
            else
                log_err "   未知错误: $output"
                queue_index=$((queue_index + 1)) 
            fi
        fi
    done
    echo "------------------------------------------------------"
done

# --- 总结 ---
echo "======================================================"
if [ $queue_index -lt $queue_count ]; then
    remaining=$((queue_count - queue_index))
    log_warn "任务完成但有遗留：所有账号配额已满。"
    log_warn "剩余项目: $remaining"
else
    log_success "任务圆满完成！所有项目已分配。"
fi
echo "======================================================"
