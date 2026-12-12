#!/bin/bash
cd "$(dirname "$0")"
bash ./build_dmg.sh
echo ""
read -n 1 -s -r -p "برای بستن پنجره کلیدی را فشار دهید..."
echo ""
