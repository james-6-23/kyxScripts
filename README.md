# 🛠️ kyxScripts

> **个人自动化脚本工具箱**
> 
>这里收录了我日常开发、运维过程中编写的实用脚本。旨在简化重复性工作，提升效率。

[![License](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Shell](https://img.shields.io/badge/Shell-Bash-green.svg)](https://www.gnu.org/software/bash/)

---

## 📋 脚本索引

| 脚本文件 | 功能简介 | 快速预览 |
|:---------|:---------|:---------|
| **[auto_billing.sh](./auto_billing.sh)** | ☁️ **GCP 账单调度**<br>自动扫描项目并均衡分配到有效的结算账户 | [查看详情](#-1-auto_billingsh) |
| **[dev-trail-billing-accounts-rename.sh](./dev-trail-billing-accounts-rename.sh)** | 🏷️ **GCP 账户重命名**<br>批量为结算账户设置统一前缀和自增编号 | [查看详情](#-2-dev-trail-billing-accounts-renamesh) |
| **[gcp-rename_and_link.sh](./gcp-rename_and_link.sh)** | 🚀 **一站式初始化**<br>交互式重命名 + 自动绑定项目（推荐新环境使用） | [查看详情](#-3-gcp-rename_and_linksh) |

---

## 📦 脚本详情

### 🔹 1. [auto_billing.sh](./auto_billing.sh)

> **智能账单调度器**：自动扫描 Google Cloud 资源，将未绑定或异常的项目“负载均衡”到可用的结算账户上。

- **核心功能**：
  - ✅ **全自动扫描**：识别所有活跃项目与可用结算账户。
  - 🔄 **智能分配**：自动修复失效绑定，分配无主项目。
  - 🛡️ **熔断机制**：单账户达配额上限时，自动切换至下一账户。
  - 📊 **状态看板**：运行结束输出清晰的资源统计。

- **一键运行**:
  ```bash
  bash <(curl -s https://raw.githubusercontent.com/james-6-23/kyxScripts/main/auto_billing.sh)
  ```

<br>

### 🔹 2. [dev-trail-billing-accounts-rename.sh](./dev-trail-billing-accounts-rename.sh)

> **批量重命名工具**：为大量混乱的 Google Cloud 结算账户建立统一的命名规范。

- **核心功能**：
  - 🔢 **增量编号**：自动检测现有最大编号，后续账户自动 `+1`。
  - 🚫 **智能跳过**：已符合命名规范的账户自动跳过，避免重复操作。
  - 🎯 **交互式排除**：运行时可指定需要排除的账号 ID，灵活控制重命名范围。
  - ⚡ **API 直连**：通过 Billing API 高效批量修改显示名称。

- **一键运行**:
  ```bash
  bash <(curl -s https://raw.githubusercontent.com/james-6-23/kyxScripts/main/dev-trail-billing-accounts-rename.sh)
  ```

- **交互示例**：
  ```
  📋 当前所有可用结算账户：
  -------------------------------------
  ACCOUNT_ID              displayName
  012345-6789AB-CDEF01    My Account 1
  AABBCC-112233-445566    My Account 2
  -------------------------------------

  是否需要排除某些账号不进行重命名？(y/N): y

  请输入要排除的账号 ID（多个账号用空格分隔，输入完成后按回车）：
  示例: 012345-6789AB-CDEF01 AABBCC-112233-445566

  排除账号: 012345-6789AB-CDEF01

  ✅ 已添加 1 个排除账号：
     - 012345-6789AB-CDEF01
  ```

<br>

### 🔹 3. [gcp-rename_and_link.sh](./gcp-rename_and_link.sh)

> **全流程初始化脚本**：将上述两个脚本的功能合二为一，适合新开通环境的快速初始化。

- **工作流程**：
  1. **交互式重命名**：运行重命名逻辑，支持排除特定账号。
  2. **自动数据刷新**：重命名完成后自动重新扫描最新状态。
  3. **智能绑定**：执行负载均衡绑定，确保所有项目都有序归位。

- **一键运行**:
  ```bash
  bash <(curl -s https://raw.githubusercontent.com/james-6-23/kyxScripts/main/gcp-rename_and_link.sh)
  ```

---

## ⚖️ 许可证

本项目采用 [MIT License](LICENSE) 开源协议

<p align="right">
  <sub>Made by <a href="https://github.com/james-6-23">james-6-23</a></sub>
</p>
