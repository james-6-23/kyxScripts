#!/bin/bash

# ================= 配置区域 =================
# 定义命名前缀 (注意：这里用单引号包裹，防止 $ 被转义)
PREFIX_STR='Dev-trail-5$-'
# ===========================================

echo "======================================================"
echo "    Google Cloud 结算账户批量重命名工具"
echo "======================================================"

# --- 交互式排除账号 ---
declare -a EXCLUDE_LIST=()

echo ""
echo "📋 当前所有可用结算账户："
echo "-------------------------------------"
gcloud billing accounts list --filter="open=true" --format="table(ACCOUNT_ID,displayName)"
echo "-------------------------------------"
echo ""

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
echo "=== 启动智能增量重命名程序 ==="

# 1. 获取访问令牌
TOKEN=$(gcloud auth print-access-token)

# 2. 计算当前最大的编号 (Auto-Increment Logic)
max_num=0
echo "正在扫描现有编号..."

# 获取所有账号名称，筛选出符合前缀的，提取后面的数字
# 逻辑：列出 -> 筛选包含前缀的行 -> 提取 - 后面的数字 -> 排序 -> 取最大值
existing_max=$(gcloud billing accounts list --format="value(displayName)" | grep -F "$PREFIX_STR" | awk -F'-' '{print $NF}' | sort -nr | head -n1)

if [[ -n "$existing_max" ]]; then
    max_num=$existing_max
    echo ">>> 检测到当前最大编号为: $max_num"
else
    echo ">>> 未检测到现有编号，将从 1 开始。"
fi

# 下一个编号从 max + 1 开始
next_num=$((max_num + 1))

echo "-------------------------------------"

# 3. 遍历账号并应用判断条件
# 使用进程替换避免子shell变量隔离问题
while IFS=$'\t' read -r account_id current_name; do

    # --- 检查是否在排除列表中 ---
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

    # --- 前置判断条件 ---
    # 检查当前名字是否已经以 PREFIX_STR 开头
    if [[ "$current_name" == "$PREFIX_STR"* ]]; then
        echo "⏭️  跳过: [$current_name] (格式已符合)"
        continue
    fi

    # --- 如果不符合格式，则进行重命名 ---
    new_name="${PREFIX_STR}${next_num}"
    
    echo -n "✏️  发现新账号 [$current_name]，重命名为 -> [$new_name] ... "
    
    # 调用 API 进行修改
    response=$(curl -s -X PATCH \
        -H "Authorization: Bearer $TOKEN" \
        -H "Content-Type: application/json" \
        "https://cloudbilling.googleapis.com/v1/billingAccounts/$account_id?updateMask=displayName" \
        -d "{\"displayName\": \"$new_name\"}")

    # 检查结果
    if [[ $response == *"$new_name"* ]]; then
        echo "✅ 成功"
        # 只有成功了，编号才加 1
        next_num=$((next_num + 1))
    else
        echo "❌ 失败"
        echo "   错误详情: $response"
    fi

done < <(gcloud billing accounts list --filter="open=true" --format="value(ACCOUNT_ID,displayName)")

echo "-------------------------------------"
echo "全部处理完毕！"
# 验证结果
gcloud billing accounts list
