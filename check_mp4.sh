# 顏色定義
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color

if [ $# -eq 0 ]; then
    echo -e "${YELLOW}用法: $0 <檔案路徑1> [檔案路徑2 ...]${NC}"
    echo "提示: 可直接將 Finder 中的檔案拖曳到終端機視窗輸入路徑。"
    exit 1
fi

for FILE in "$@"; do
    echo "============================================================"
    echo -e "${CYAN}檢查目標:${NC} $FILE"

    # 檢查檔案是否存在
    if [ ! -e "$FILE" ]; then
        echo -e "${RED}[錯誤] 找不到檔案。${NC}"
        continue
    fi

    # 檢查是否為資料夾 (例如偽裝成檔案的 .app 應用程式套件)
    if [ -d "$FILE" ]; then
        echo -e "${RED}[高風險警告] 這是一個資料夾或應用程式套件 (.app Bundle)，絕非純影片檔！${NC}"
        continue
    fi

    FILENAME=$(basename "$FILE")
    RISK_FLAG=0

    # ------------------------------------------------------------
    # 方法 A: Finder 屬性與副檔名偽裝檢查
    # ------------------------------------------------------------
    echo -e "\n${CYAN}--- [方法 A] Finder 屬性與副檔名檢查 ---${NC}"

    # 1. 取得 Finder「種類」(Kind) 與「內容類型」(UTI)
    KIND=$(mdls -raw -name kMDItemKind "$FILE" 2>/dev/null)
    UTI=$(mdls -raw -name kMDItemContentType "$FILE" 2>/dev/null)
    echo "Finder 顯示種類 : ${KIND:-未知 (可能未建立 Spotlight 索引)}"
    echo "系統內容類型(UTI): ${UTI:-未知}"

    if [[ "$UTI" == *"executable"* ]] || [[ "$UTI" == *"application"* ]] || [[ "$UTI" == *"script"* ]]; then
        echo -e "${RED}[危險] 系統將此檔案判定為可執行檔或應用程式！${NC}"
        RISK_FLAG=1
    fi

    # 2. 檢查是否開啟「隱藏副檔名」屬性 (FinderInfo 旗標)
    FINDER_INFO=$(xattr -p com.apple.FinderInfo "$FILE" 2>/dev/null)
    if [ -n "$FINDER_INFO" ]; then
        echo -e "${YELLOW}[注意] 檔案帶有自訂 FinderInfo 屬性（可能設定了隱藏副檔名或自訂圖示）。${NC}"
    fi

    # 3. 檢查真實副檔名與雙重副檔名偽裝
    EXT="${FILENAME##*.}"
    EXT_LOWER=$(echo "$EXT" | tr '[:upper:]' '[:lower:]')
    echo "真實副檔名      : .$EXT"

    if [ "$EXT_LOWER" != "mp4" ]; then
        echo -e "${RED}[危險] 真實副檔名並非 .mp4，而是 .$EXT！${NC}"
        RISK_FLAG=1
    elif [[ "$FILENAME" =~ \.(app|command|sh|pkg|dmg|exe|scr|bat|vbs|js|scpt|workflow)\.mp4$ ]]; then
        echo -e "${YELLOW}[警告] 檔名包含可疑的雙重副檔名結構。${NC}"
    fi

    # ------------------------------------------------------------
    # 方法 B: file 指令實體檔案標頭 (Magic Bytes) 驗證
    # ------------------------------------------------------------
    echo -e "\n${CYAN}--- [方法 B] 檔案標頭 (Magic Bytes) 深度驗證 ---${NC}"
    FILE_DESC=$(file -b "$FILE")
    MIME_TYPE=$(file -b --mime-type "$FILE")
    echo "實體特徵描述    : $FILE_DESC"
    echo "MIME 類型       : $MIME_TYPE"

    # 驗證是否為合法 MP4 / ISO Media 容器
    if [[ "$MIME_TYPE" == "video/mp4" ]] && [[ "$FILE_DESC" == *"ISO Media"* || "$FILE_DESC" == *"MP4"* ]]; then
        echo -e "${GREEN}[通過] 檔案標頭符合標準 MP4 影音容器格式。${NC}"
    else
        echo -e "${RED}[危險] 檔案內容與 MP4 格式不符！可能是偽裝的執行檔、壓縮檔或腳本。${NC}"
        RISK_FLAG=1
    fi

    # 檢查並自動消除 Unix 執行權限 (+x)
    if [ -x "$FILE" ]; then
        BEFORE_PERM=$(stat -f "%Sp" "$FILE")
        # 偵測檔案所在磁碟的檔案系統類型
        DEV=$(df -P "$FILE" | awk 'NR==2 {print $1}')
        FS_TYPE=$(mount | awk -v dev="$DEV" '$1 == dev {match($0, /\([^,]+/); print substr($0, RSTART+1, RLENGTH-1); exit}')
        FS_LOWER=$(echo "$FS_TYPE" | tr '[:upper:]' '[:lower:]')

        if [[ "$FS_LOWER" == "exfat" || "$FS_LOWER" == "msdos" || "$FS_LOWER" == "ntfs" ]]; then
            echo -e "${CYAN}[略過] 檔案位於 ${FS_TYPE} 磁碟，不支援 Unix 權限位元（$BEFORE_PERM 為系統掛載預設值，無需修改）。${NC}"
        else
            echo -e "${YELLOW}[修正] 偵測到可執行權限 ($BEFORE_PERM)，正在自動移除...${NC}"
            chmod a-x "$FILE" 2>/dev/null
            AFTER_PERM=$(stat -f "%Sp" "$FILE")
            if [ ! -x "$FILE" ]; then
                echo -e "${GREEN}[已消除] 可執行權限已移除，目前權限：$AFTER_PERM${NC}"
            else
                echo -e "${RED}[未變更] 權限仍為 $AFTER_PERM（可能為唯讀磁碟、ACL 限制或權限不足）。${NC}"
            fi
        fi
    fi

    # ------------------------------------------------------------
    # 綜合評估結論
    # ------------------------------------------------------------
    echo -e "\n${CYAN}--- 綜合評估結果 ---${NC}"
    if [ $RISK_FLAG -eq 0 ]; then
        echo -e "${GREEN}✅ 安全：確認為正常的 MP4 影片檔，無偽裝成執行檔的跡象。${NC}"
    else
        echo -e "${RED}🚨 高風險：檢測到異常特徵，請勿雙擊開啟或執行此檔案！${NC}"
    fi
done
echo "============================================================"