#!/bin/bash

# Allora Network 修复补丁脚本 - 修复 JSON 解析问题
set -e

# 颜色定义
GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

# 日志函数
log_info() { echo -e "${GREEN}[INFO]${NC} $1"; }
log_step() { echo -e "${BLUE}==>${NC} $1"; }
log_warn() { echo -e "${YELLOW}[WARN]${NC} $1"; }
log_error() { echo -e "${RED}[ERROR]${NC} $1"; }

# 常量定义
PROJECT_DIR="allora-offchain-node"
PROJECT_ABS_PATH="$HOME/$PROJECT_DIR"
MAIN_GO_FILE="$PROJECT_ABS_PATH/adapter/api/apiadapter/main.go"
BACKUP_FILE="$MAIN_GO_FILE.backup.$(date +%Y%m%d_%H%M%S)"

# 检查项目目录是否存在
check_project_exists() {
    if [ ! -d "$PROJECT_ABS_PATH" ]; then
        log_error "项目目录不存在: $PROJECT_ABS_PATH"
        log_info "请先运行安装脚本部署项目"
        exit 1
    fi
    
    if [ ! -f "$MAIN_GO_FILE" ]; then
        log_error "main.go 文件不存在: $MAIN_GO_FILE"
        log_info "项目结构可能不正确"
        exit 1
    fi
    log_info "✅ 项目目录检查通过"
}

# 停止项目服务
stop_services() {
    log_step "1. 停止 Allora 服务..."
    
    cd "$PROJECT_ABS_PATH"
    
    if docker compose ps | grep -q "Up"; then
        log_info "停止运行中的服务..."
        docker compose down
        sleep 5
        
        # 确认服务已停止
        if docker compose ps | grep -q "Up"; then
            log_error "❌ 服务停止失败"
            exit 1
        else
            log_info "✅ 所有服务已停止"
        fi
    else
        log_info "✅ 服务未运行，无需停止"
    fi
}

# 备份原文件
backup_original_file() {
    log_step "2. 备份原文件..."
    
    if [ -f "$MAIN_GO_FILE" ]; then
        cp "$MAIN_GO_FILE" "$BACKUP_FILE"
        log_info "✅ 原文件已备份: $BACKUP_FILE"
    else
        log_error "❌ 要修复的文件不存在: $MAIN_GO_FILE"
        exit 1
    fi
}

# 应用修复补丁
apply_fix_patch() {
    log_step "3. 应用 JSON 解析修复补丁..."
    
    # 检查是否已经应用过修复
    if grep -q "Try to parse as JSON and extract prediction field" "$MAIN_GO_FILE"; then
        log_info "✅ 修复似乎已经应用过，跳过修复步骤"
        return 0
    fi
    
    # 创建修复补丁
    cat > /tmp/allora_fix.patch << 'EOF'
--- a/main.go
+++ b/main.go
@@ -X,Y +X,Y @@ func (a *AlloraAdapter) CalcInference(node lib.WorkerConfig, blockHeight int64) (string, error) {
        response, err := requestEndpoint(url)
        if err != nil {
                return "", err
        }
 
+       // Try to parse as JSON and extract prediction field
+       var jsonData map[string]interface{}
+       if err := json.Unmarshal([]byte(response), &jsonData); err == nil {
+               // Successfully parsed as JSON, try to extract prediction
+               if prediction, ok := jsonData["prediction"]; ok {
+                       // Convert prediction to string
+                       predictionStr := fmt.Sprintf("%v", prediction)
+                       log.Debug().Str("prediction", predictionStr).Msg("Extracted prediction from JSON response")
+                       return predictionStr, nil
+               }
+               // JSON parsed but no prediction field, log warning and return original
+               log.Warn().Msg("Response is JSON but contains no 'prediction' field, returning original response")
+       }
+
        return response, nil
 }
EOF

    # 应用补丁
    cd "$(dirname "$MAIN_GO_FILE")"
    if patch -p1 -l < /tmp/allora_fix.patch; then
        log_info "✅ 补丁应用成功"
        rm -f /tmp/allora_fix.patch
    else
        log_error "❌ 补丁应用失败，使用直接修改方式..."
        apply_direct_fix
    fi
}

# 直接修改方式（如果补丁失败）
apply_direct_fix() {
    log_info "尝试直接修改文件..."
    
    # 使用 sed 在特定位置插入修复代码
    sed -i '/response, err := requestEndpoint(url)/,/return response, nil/ {
        /return response, nil/i \
\
\       // Try to parse as JSON and extract prediction field\
\       var jsonData map[string]interface{}\
\       if err := json.Unmarshal([]byte(response), &jsonData); err == nil {\
\               // Successfully parsed as JSON, try to extract prediction\
\               if prediction, ok := jsonData["prediction"]; ok {\
\                       // Convert prediction to string\
\                       predictionStr := fmt.Sprintf("%v", prediction)\
\                       log.Debug().Str("prediction", predictionStr).Msg("Extracted prediction from JSON response")\
\                       return predictionStr, nil\
\               }\
\               // JSON parsed but no prediction field, log warning and return original\
\               log.Warn().Msg("Response is JSON but contains no 'prediction' field, returning original response")\
\       }\
    }' "$MAIN_GO_FILE"
    
    log_info "✅ 直接修改完成"
}

# 验证修复
verify_fix() {
    log_step "4. 验证修复..."
    
    if grep -q "Try to parse as JSON and extract prediction field" "$MAIN_GO_FILE"; then
        log_info "✅ JSON 解析代码已添加"
    else
        log_error "❌ 修复验证失败"
        exit 1
    fi
    
    if grep -q "json.Unmarshal" "$MAIN_GO_FILE"; then
        log_info "✅ JSON 解析函数已添加"
    else
        log_error "❌ JSON 解析函数添加失败"
        exit 1
    fi
    
    log_info "✅ 修复验证通过"
}

# 重新构建服务
rebuild_services() {
    log_step "5. 重新构建并启动服务..."
    
    cd "$PROJECT_ABS_PATH"
    
    log_info "重新构建 Docker 镜像..."
    if docker compose build; then
        log_info "✅ 镜像构建成功"
    else
        log_error "❌ 镜像构建失败"
        exit 1
    fi
    
    log_info "启动服务..."
    if docker compose up -d; then
        log_info "✅ 服务启动成功"
    else
        log_error "❌ 服务启动失败"
        exit 1
    fi
    
    # 等待服务完全启动
    log_info "等待服务启动..."
    for i in {1..20}; do
        if docker ps | grep -q "allora-offchain-node" && docker ps | grep allora-offchain-node | grep -q "Up"; then
            log_info "✅ Offchain 节点正在运行"
            break
        fi
        echo -n "."
        sleep 2
    done
    echo ""
}

# 检查修复效果
check_fix_result() {
    log_step "6. 检查修复效果..."
    
    cd "$PROJECT_ABS_PATH"
    
    log_info "检查服务状态..."
    docker compose ps
    
    log_info "检查推理服务..."
    if curl -s http://localhost:8000/health > /dev/null; then
        log_info "✅ 推理服务正常"
    else
        log_warn "⚠️ 推理服务检查失败，可能还在启动中"
    fi
    
    log_info "查看最近日志..."
    echo "=== 最近日志 ==="
    docker compose logs offchain-node --tail=10
    
    log_info "监控错误日志（等待10秒）..."
    if docker compose logs offchain-node --tail=5 | grep -q "error converting infererValue to Dec"; then
        log_error "❌ 修复可能未生效，仍然存在 JSON 解析错误"
        return 1
    else
        log_info "✅ 未发现 JSON 解析错误，修复可能已生效"
    fi
}

# 显示修复信息
show_fix_info() {
    log_step "🎉 修复补丁应用完成！"
    echo ""
    echo "📋 修复内容:"
    echo "   - 在 CalcInference 函数中添加 JSON 解析逻辑"
    echo "   - 自动提取 prediction 字段值"
    echo "   - 保持向后兼容性"
    echo ""
    echo "🔧 文件修改:"
    echo "   - 修复文件: $MAIN_GO_FILE"
    echo "   - 备份文件: $BACKUP_FILE"
    echo ""
    echo "📊 验证方法:"
    echo "   - 查看日志是否还有 'error converting infererValue to Dec' 错误"
    echo "   - 检查交易是否成功提交"
    echo ""
    echo "💡 后续操作:"
    echo "   - 持续监控日志: cd $PROJECT_ABS_PATH && docker compose logs -f"
    echo "   - 如需恢复: cp $BACKUP_FILE $MAIN_GO_FILE && docker compose restart"
    echo ""
}

# 主修复函数
main_fix() {
    echo "================================================"
    echo "🔧 Allora Network JSON 解析修复脚本"
    echo "================================================"
    
    check_project_exists
    stop_services
    backup_original_file
    apply_fix_patch
    verify_fix
    rebuild_services
    sleep 10  # 给服务一些启动时间
    check_fix_result
    show_fix_info
    
    echo "================================================"
    log_info "✅ 修复补丁应用完成！"
    echo "================================================"
}

# 脚本执行
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main_fix
fi