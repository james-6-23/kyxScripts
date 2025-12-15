#!/bin/bash

# ================= 配置区域 =================
# 定义命名前缀 (注意：这里用单引号包裹，防止 $ 被转义)
PREFIX_STR='Dev-trail-5$-'
# ===========================================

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
# 使用 tab 作为分隔符读取 ID 和 Name
gcloud billing accounts list --filter="open=true" --format="value(ACCOUNT_ID,displayName)" | while IFS=$'\t' read -r account_id current_name; do
    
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

done

echo "-------------------------------------"
echo "全部处理完毕！"
# 验证结果
gcloud billing accounts list
