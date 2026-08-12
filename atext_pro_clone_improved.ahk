; ==================================================================
; aText Pro Clone для KasmVNC (Темная тема + 3 Панели) - УЛУЧШЕННАЯ ВЕРСИЯ
; Горячие клавиши:
; Ctrl + W  — Главное окно (Менеджер папок и фраз)
; Ctrl + Q  — Быстрый поиск фразы
; Ctrl + E  — Экспорт базы в JSON/CSV
; Ctrl + I  — Импорт базы из JSON/CSV
; Ctrl + S  — Статистика использования
; Ctrl + D  — Дублирование выбранного шаблона
; F2        — Переименовать категорию
; F5        — Обновить список (рефреш)
; ==================================================================
#NoEnv
#SingleInstance Force
SetKeyDelay, 15
SetBatchLines, -1
SetWorkingDir, %A_ScriptDir%

global DBFile := "atext_database.txt"
global StatsFile := "atext_stats.json"
global Snippets := []
global HotstringDB := {}
global Categories := []
global CurrentViewMap := []
global CurrentGlobalIdx := 0
global UsageStats := {}
global LastSearchTerm := ""
global ClipboardHistory := []
global MaxClipboardHistory := 10

; --- ЦВЕТОВАЯ СХЕМА (ТЕМНАЯ КАК В aTEXT) ---
global BgColor := "111111"
global ControlBg := "1E1E1E"
global TextColor := "E0E0E0"
global AccentColor := "4CAF50"
global ErrorColor := "F44336"
global WarningColor := "FF9800"

; Инициализация
if !FileExist(DBFile) {
    CreateDefaultDB()
}
LoadDB()
LoadStats()

; ==================================================================
; ГЛАВНОЕ ОКНО - МЕНЕДЖЕР ШАБЛОНОВ (Ctrl + W)
; ==================================================================
^w::
if WinExist("aText Pro Clone - Менеджер") {
    WinActivate
    return
}

Gui, Manager:New
Gui, Manager:+LabelManagerGui
Gui, Manager:Color, %BgColor%, %ControlBg%
Gui, Manager:Font, s10 c%TextColor%, Segoe UI

; Верхняя панель с поиском и кнопками
Gui, Manager:Add, Text, x10 y10 c888888, ПОИСК ПО ВСЕМУ:
Gui, Manager:Add, Edit, x120 y8 w200 vGlobalSearch gGlobalSearchHandler, 
Gui, Manager:Add, Button, x330 y5 w80 h25 gQuickFilter, Фильтр
Gui, Manager:Add, Button, x420 y5 w80 h25 gExportData, Экспорт
Gui, Manager:Add, Button, x510 y5 w80 h25 gImportData, Импорт
Gui, Manager:Add, Button, x600 y5 w80 h25 gShowStats, Статистика
Gui, Manager:Add, Button, x690 y5 w80 h25 gToggleAlwaysOnTop, Поверх окон

; Подсчет количества для заголовков
catCount := Categories.Length()
snipCount := Snippets.Length()

; 1 КОЛОНКА: Папки (Категории)
Gui, Manager:Add, Text, x10 y45 w200 c888888, КАТЕГОРИИ (%catCount%):
Gui, Manager:Add, ListBox, x10 y65 w200 h420 vCatList gCatSelect -Multi, % GetCategoriesStr()
Gui, Manager:Add, Button, x10 y495 w60 h25 gAddCategory, + Кат.
Gui, Manager:Add, Button, x75 y495 w60 h25 gRenameCategory, F2
Gui, Manager:Add, Button, x140 y495 w60 h25 gDeleteCategory, - Кат.

; 2 КОЛОНКА: Фрагменты
Gui, Manager:Add, Text, x220 y45 w250 c888888, ФРАГМЕНТЫ (%snipCount%):
Gui, Manager:Add, ListView, x220 y65 w250 h420 vSnipList gSnipSelect -Multi +Grid +AltSubmit +Report, Код|Превью|Исп.
LV_ModifyCol(1, 60)
LV_ModifyCol(2, 130)
LV_ModifyCol(3, 50)

Gui, Manager:Add, Button, x220 y495 w60 h25 gNewSnippet, Новый
Gui, Manager:Add, Button, x285 y495 w60 h25 gDuplicateSnippet, Копия
Gui, Manager:Add, Button, x350 y495 w60 h25 gRefreshList, F5
Gui, Manager:Add, Button, x415 y495 w55 h25 gDeleteSnippet, Удалить

; 3 КОЛОНКА: Редактор (Справа)
Gui, Manager:Add, Text, x490 y45 w400 c888888, КАТЕГОРИЯ:
Gui, Manager:Add, Edit, x490 y65 w400 vEditFolder

Gui, Manager:Add, Text, x490 y105 w400 c888888, СОКРАЩЕНИЕ (Hotstring):
Gui, Manager:Add, Edit, x490 y125 w400 vEditAbbr

Gui, Manager:Add, Text, x490 y165 w400 c888888, РАЗВЕРНУТЫЙ ТЕКСТ (`n - новая строка, ``n - литерал `\n):
Gui, Manager:Add, Edit, x490 y185 w400 h280 vEditText Multi WantTab

; Кнопки управления
Gui, Manager:Font, s10 cBlack, Segoe UI
Gui, Manager:Add, Button, x490 y475 w120 h45 gSaveSnippet, Сохранить
Gui, Manager:Add, Button, x620 y475 w120 h45 gClearForm, Очистить
Gui, Manager:Add, Button, x750 y475 w120 h45 gDeleteSnippet, Удалить

; Статус бар
Gui, Manager:Add, StatusBar, , Готово | Шаблонов: %snipCount% | Категорий: %catCount%

Gui, Manager:Show, w910 h540, aText Pro Clone - Менеджер
return

GlobalSearchHandler:
Gui, Manager:Submit, NoHide
QuickFilter()
return

QuickFilter:
Gui, Manager:Submit, NoHide
filter := GlobalSearch
Loop, Parse, filter, `n, `r
{
    if (A_LoopField = "")
        continue
    LastSearchTerm := A_LoopField
    break
}

; Фильтрация категорий
GuiControl, Manager:, CatList, |
filteredCats := []
For i, cat in Categories {
    if (LastSearchTerm = "" || InStr(cat, LastSearchTerm, false)) {
        filteredCats.Push(cat)
        GuiControl, Manager:, CatList, |%cat%
    }
}

; Фильтрация сниппетов
LV_Delete()
CurrentViewMap := []
For idx, item in Snippets {
    if (LastSearchTerm = "" || InStr(item.Folder, LastSearchTerm, false) || InStr(item.Abbr, LastSearchTerm, false) || InStr(item.Text, LastSearchTerm, false)) {
        CurrentViewMap.Push(idx)
        preview := StrReplace(item.Text, "`n", " ")
        if (StrLen(preview) > 35)
            preview := SubStr(preview, 1, 35) "..."
        usageCount := UsageStats.HasKey(item.Abbr) ? UsageStats[item.Abbr] : 0
        LV_Add("", item.Abbr, preview, usageCount)
    }
}

SB_SetText("Фильтр: " . LastSearchTerm . " | Найдено: " . CurrentViewMap.Length(), 1)
return

CatSelect:
Gui, Manager:Submit, NoHide
LV_Delete()
CurrentViewMap := []
selectedCat := CatList

For idx, item in Snippets {
    if (selectedCat = "" || item.Folder = selectedCat) {
        CurrentViewMap.Push(idx)
        preview := StrReplace(item.Text, "`n", " ")
        if (StrLen(preview) > 35)
            preview := SubStr(preview, 1, 35) "..."
        usageCount := UsageStats.HasKey(item.Abbr) ? UsageStats[item.Abbr] : 0
        LV_Add("", item.Abbr, preview, usageCount)
    }
}

SB_SetText("Категория: " . selectedCat . " | Всего: " . CurrentViewMap.Length(), 1)
return

SnipSelect:
Gui, Manager:Submit, NoHide
RowNumber := LV_GetNext(0)
if (RowNumber > 0) {
    CurrentGlobalIdx := CurrentViewMap[RowNumber]
    GuiControl, Manager:, EditFolder, % Snippets[CurrentGlobalIdx].Folder
    GuiControl, Manager:, EditAbbr, % Snippets[CurrentGlobalIdx].Abbr
    GuiControl, Manager:, EditText, % Snippets[CurrentGlobalIdx].Text
    SB_SetText("Выбрано: " . Snippets[CurrentGlobalIdx].Abbr, 2)
}
return

NewSnippet:
CurrentGlobalIdx := 0
GuiControl, Manager:, EditFolder, % Categories[1] ? Categories[1] : "Без папки"
GuiControl, Manager:, EditAbbr, 
GuiControl, Manager:, EditText, 
LV_Modify(0, "-Select")
SB_SetText("Режим: Новый шаблон", 1)
return

DuplicateSnippet:
if (CurrentGlobalIdx > 0) {
    CurrentGlobalIdx := 0
    GuiControl, Manager:, EditFolder, % Snippets[CurrentViewMap[LV_GetNext(0)]].Folder
    GuiControl, Manager:, EditAbbr, % Snippets[CurrentViewMap[LV_GetNext(0)]].Abbr . "_copy"
    GuiControl, Manager:, EditText, % Snippets[CurrentViewMap[LV_GetNext(0)]].Text
    SB_SetText("Режим: Дублирование", 1)
} else {
    MsgBox, 48, Ошибка, Сначала выберите шаблон для дублирования.
}
return

SaveSnippet:
Gui, Manager:Submit, NoHide
if (EditText = "") {
    MsgBox, 48, Ошибка, Текст шаблона не может быть пустым!
    return
}
if (EditFolder = "")
    EditFolder := "Без папки"

if (EditAbbr = "") {
    MsgBox, 48, Ошибка, Код сокращения не может быть пустым!
    return
}

; Проверка на дубликат кода
For idx, item in Snippets {
    if (item.Abbr = EditAbbr && idx != CurrentGlobalIdx) {
        MsgBox, 36, Предупреждение, Шаблон с кодом "%EditAbbr%" уже существует!`nЗаменить его?
        IfMsgBox, No
            return
        Snippets.RemoveAt(idx)
        break
    }
}

if (CurrentGlobalIdx > 0) {
    ; Обновление существующего
    oldAbbr := Snippets[CurrentGlobalIdx].Abbr
    Snippets[CurrentGlobalIdx].Folder := EditFolder
    Snippets[CurrentGlobalIdx].Abbr := EditAbbr
    Snippets[CurrentGlobalIdx].Text := EditText
    
    ; Перенос статистики
    if (oldAbbr != EditAbbr && UsageStats.HasKey(oldAbbr)) {
        UsageStats[EditAbbr] := UsageStats[oldAbbr]
        UsageStats.Delete(oldAbbr)
    }
} else {
    ; Создание нового
    Snippets.Push({Folder: EditFolder, Abbr: EditAbbr, Text: EditText})
    UsageStats[EditAbbr] := 0
}

SaveDB()
SaveStats()
ReloadDB()
RefreshUI()
SB_SetText("Сохранено: " . EditAbbr, 1)
TrayTip, Успех, Шаблон "%EditAbbr%" сохранен!, 2, 1
return

ClearForm:
CurrentGlobalIdx := 0
GuiControl, Manager:, EditFolder, % Categories[1] ? Categories[1] : "Без папки"
GuiControl, Manager:, EditAbbr, 
GuiControl, Manager:, EditText, 
LV_Modify(0, "-Select")
SB_SetText("Форма очищена", 1)
return

DeleteSnippet:
if (CurrentGlobalIdx > 0) {
    deletedAbbr := Snippets[CurrentGlobalIdx].Abbr
    MsgBox, 36, Подтверждение, Удалить шаблон "%deletedAbbr%" навсегда?
    IfMsgBox, Yes 
    {
        Snippets.RemoveAt(CurrentGlobalIdx)
        if (UsageStats.HasKey(deletedAbbr))
            UsageStats.Delete(deletedAbbr)
        CurrentGlobalIdx := 0
        SaveDB()
        SaveStats()
        ReloadDB()
        RefreshUI()
        SB_SetText("Удалено: " . deletedAbbr, 1)
    }
} else {
    MsgBox, 48, Ошибка, Сначала выберите шаблон для удаления.
}
return

AddCategory:
InputBox, NewCat, Новая категория, Введите название новой категории:, , 300, 150
if (ErrorLevel = 0 && NewCat != "") {
    if (!Categories.Contains(NewCat)) {
        Categories.Push(NewCat)
        SaveDB()
        RefreshUI()
        SB_SetText("Добавлена категория: " . NewCat, 1)
    } else {
        MsgBox, 48, Ошибка, Категория "%NewCat%" уже существует!
    }
}
return

RenameCategory:
Gui, Manager:Submit, NoHide
if (CatList = "") {
    MsgBox, 48, Ошибка, Выберите категорию для переименования.
    return
}

InputBox, NewName, Переименовать категорию, Новое название для "%CatList%":, , 300, 150, , , , , , %CatList%
if (ErrorLevel = 0 && NewName != "" && NewName != CatList) {
    ; Обновляем все шаблоны в этой категории
    For idx, item in Snippets {
        if (item.Folder = CatList)
            Snippets[idx].Folder := NewName
    }
    
    ; Обновляем список категорий
    Categories[Categories.IndexOf(CatList)] := NewName
    
    SaveDB()
    ReloadDB()
    RefreshUI()
    SB_SetText("Переименовано: " . CatList . " -> " . NewName, 1)
}
return

DeleteCategory:
Gui, Manager:Submit, NoHide
if (CatList = "") {
    MsgBox, 48, Ошибка, Выберите категорию для удаления.
    return
}

; Подсчет шаблонов в категории
count := 0
For idx, item in Snippets {
    if (item.Folder = CatList)
        count++
}

if (count > 0) {
    MsgBox, 48, Ошибка, Нельзя удалить категорию "%CatList%", так как в ней есть шаблоны (%count% шт.).`nСначала переместите или удалите шаблоны.
    return
}

MsgBox, 36, Подтверждение, Удалить пустую категорию "%CatList%"?
IfMsgBox, Yes {
    Categories.RemoveAt(Categories.IndexOf(CatList))
    SaveDB()
    ReloadDB()
    RefreshUI()
    SB_SetText("Удалена категория: " . CatList, 1)
}
return

RefreshList:
RefreshUI()
SB_SetText("Список обновлен", 1)
return

ExportData:
FileSelectFile, ExportPath, S1, atext_export_%A_Now%.json, Экспорт базы данных, JSON Files (*.json);CSV Files (*.csv);Text Files (*.txt)
if (ExportPath != "") {
    Extension := StrSplit(ExportPath, ".")[StrSplit(ExportPath, ".").MaxIndex()]
    
    if (Extension = "json") {
        ExportToJSON(ExportPath)
    } else if (Extension = "csv") {
        ExportToCSV(ExportPath)
    } else {
        ExportToTXT(ExportPath)
    }
    
    TrayTip, Экспорт, База экспортирована в %ExportPath%, 3, 1
    SB_SetText("Экспорт выполнен: " . ExportPath, 1)
}
return

ImportData:
FileSelectFile, ImportPath, 3, , Импорт базы данных, JSON Files (*.json);CSV Files (*.csv);Text Files (*.txt)
if (ImportPath != "") {
    Extension := StrSplit(ImportPath, ".")[StrSplit(ImportPath, ".").MaxIndex()]
    
    MsgBox, 36, Подтверждение импорта, Это действие объединит импортированные данные с текущей базой.`nПродолжить?
    IfMsgBox, Yes {
        if (Extension = "json") {
            ImportFromJSON(ImportPath)
        } else if (Extension = "csv") {
            ImportFromCSV(ImportPath)
        } else {
            ImportFromTXT(ImportPath)
        }
        
        SaveDB()
        SaveStats()
        ReloadDB()
        RefreshUI()
        TrayTip, Импорт, База импортирована из %ImportPath%, 3, 1
        SB_SetText("Импорт выполнен: " . ImportPath, 1)
    }
}
return

ShowStats:
Gui, Stats:New
Gui, Stats:+OwnerManager
Gui, Stats:Color, %BgColor%, %ControlBg%
Gui, Stats:Font, s10 c%TextColor%, Segoe UI
Gui, Stats:Add, Text, c%AccentColor% bold, СТАТИСТИКА ИСПОЛЬЗОВАНИЯ ШАБЛОНОВ
Gui, Stats:Add, ListView, x10 y40 w700 h400 vStatsLV +Grid, Код|Категория|Использований|Последнее использование

; Сортировка по использованию
sortedStats := []
For abbr, count in UsageStats {
    sortedStats.Push({Abbr: abbr, Count: count})
}

; Сортировка по убыванию
for i, val in sortedStats {
    for j, val2 in sortedStats {
        if (i < j && sortedStats[i].Count < sortedStats[j].Count) {
            temp := sortedStats[i]
            sortedStats[i] := sortedStats[j]
            sortedStats[j] := temp
        }
    }
}

totalUses := 0
For i, stat in sortedStats {
    ; Найти категорию для этого abbr
    category := "Не найдено"
    For idx, item in Snippets {
        if (item.Abbr = stat.Abbr) {
            category := item.Folder
            break
        }
    }
    LV_Add("", stat.Abbr, category, stat.Count, "N/A")
    totalUses += stat.Count
}

Gui, Stats:Add, Text, x10 y450 c888888, Всего использований: %totalUses% | Всего шаблонов: % Snippets.Length()%
Gui, Stats:Add, Button, x600 y445 w100 h30 gCloseStats, Закрыть
Gui, Stats:Show,, Статистика использования
return

CloseStats:
Gui, Stats:Destroy
return

ToggleAlwaysOnTop:
WinGet, ExStyle, ExStyle, aText Pro Clone - Менеджер
if (ExStyle & 0x8) {
    WinSet, AlwaysOnTop, Off, aText Pro Clone - Менеджер
    SB_SetText("Режим: Обычное окно", 3)
} else {
    WinSet, AlwaysOnTop, On, aText Pro Clone - Менеджер
    SB_SetText("Режим: Поверх всех окон", 3)
}
return

ManagerGuiEscape:
Gui, Manager:Hide
return

ManagerGuiClose:
Gui, Manager:Hide
return

; ==================================================================
; БЫСТРЫЙ ПОИСК (Ctrl + Q) - УЛУЧШЕННЫЙ
; ==================================================================
^q::
if WinExist("Быстрый поиск") {
    WinActivate
    return
}

Gui, Search:New
Gui, Search:+AlwaysOnTop +ToolWindow
Gui, Search:Color, %BgColor%, %ControlBg%
Gui, Search:Font, s12 c%TextColor%, Segoe UI
Gui, Search:Add, Text, c%AccentColor% bold, БЫСТРЫЙ ПОИСК И ВСТАВКА
Gui, Search:Add, Edit, vSearchTerm gDoSearch w940 x10 y40, %LastSearchTerm%
Gui, Search:Add, ListView, vSearchLV w940 h400 x10 y70 AltSubmit gSearchClick -Multi +Grid, Папка|Код|Текст|Исп.
LV_ModifyCol(1, 120)
LV_ModifyCol(2, 80)
LV_ModifyCol(3, 650)
LV_ModifyCol(4, 70)
Gui, Search:Add, Button, Default Hidden w0 h0 gInsertSearch, OK
Gui, Search:Add, Text, x10 y480 c888888, Навигация: ↑↓ - выбор, Enter - вставка, Esc - закрыть, Ctrl+C - копировать

GoSub, DoSearch
Gui, Search:Show, w960 h520, Быстрый поиск
WinActivate, Быстрый поиск
ControlFocus, Edit1, Быстрый поиск
return

DoSearch:
Gui, Search:Submit, NoHide
LV_Delete()
global SearchData := []
searchTerm := SearchTerm
LastSearchTerm := searchTerm

For i, item in Snippets {
    if (searchTerm = "" || InStr(item.Folder, searchTerm, false) || InStr(item.Abbr, searchTerm, false) || InStr(item.Text, searchTerm, false)) {
        SearchData.Push(item)
        preview := StrReplace(item.Text, "`n", " ")
        if (StrLen(preview) > 80)
            preview := SubStr(preview, 1, 80) "..."
        usageCount := UsageStats.HasKey(item.Abbr) ? UsageStats[item.Abbr] : 0
        LV_Add("", item.Folder, item.Abbr, preview, usageCount)
    }
}

if (SearchData.Length() > 0)
    LV_Modify(1, "Select Focus")
else
    LV_Insert(1, "", "Ничего не найдено", "-", "-", "0")
    
GuiControl, Search:, SearchTerm, %searchTerm%
return

SearchClick:
if (A_GuiEvent = "DoubleClick")
    GoSub, InsertSearch
return

InsertSearch:
Gui, Search:Submit
Row := LV_GetNext(0)
if (Row > 0 && Row <= SearchData.Length()) {
    text := SearchData[Row].Text
    abbr := SearchData[Row].Abbr
    
    ; Обновление статистики
    if (!UsageStats.HasKey(abbr))
        UsageStats[abbr] := 0
    UsageStats[abbr]++
    SaveStats()
    
    Gui, Search:Hide
    Sleep, 100
    
    ; Вставка текста
    SendEvent, {Text}%text%
    
    TrayTip, Вставлено, Шаблон "%abbr%" использован., 1, 1
}
return

SearchGuiEscape:
Gui, Search:Hide
return

SearchGuiClose:
Gui, Search:Hide
return

#IfWinActive Быстрый поиск
Down::ControlSend, SysListView321, {Down}, Быстрый поиск
Up::ControlSend, SysListView321, {Up}, Быстрый поиск
Enter::GoSub, InsertSearch
^c::
    Row := LV_GetNext(0)
    if (Row > 0 && Row <= SearchData.Length()) {
        Clipboard := SearchData[Row].Text
        TrayTip, Скопировано, Текст скопирован в буфер обмена, 1, 1
    }
    return
#IfWinActive

; ==================================================================
; ДВИЖОК ПРОГРАММЫ (АВТОЗАМЕНА И БД)
; ==================================================================
TriggerSnippet:
    triggered := StrReplace(A_ThisHotkey, ":OX:")
    if (HotstringDB.HasKey(triggered)) {
        text := HotstringDB[triggered]
        
        ; Обновление статистики
        if (!UsageStats.HasKey(triggered))
            UsageStats[triggered] := 0
        UsageStats[triggered]++
        SaveStats()
        
        SendEvent, {Text}%text%
        
        ; Визуальное подтверждение (опционально)
        ; TrayTip, Вставлено, %triggered%, 1, 1
    }
return

ToLatin(str) {
    cyr := "асеорхуАВЕКМНОРСХТ"
    lat := "aceopxyABEKMHOPCXT"
    out := ""
    Loop, Parse, str
    {
        pos := InStr(cyr, A_LoopField, true)
        if (pos > 0)
            out .= SubStr(lat, pos, 1)
        else
            out .= A_LoopField
    }
    return out
}

GetCategoriesStr() {
    str := ""
    For i, cat in Categories
        str .= cat "|"
    return RTrim(str, "|")
}

LoadDB() {
    global DBFile, Snippets, HotstringDB, Categories
    Snippets := []
    HotstringDB := {}
    catSet := {}
    Categories := []
    
    if !FileExist(DBFile)
        return
        
    FileRead, FileContent, *t %DBFile%
    Loop, Parse, FileContent, `n, `r
    {
        if (A_LoopField = "")
            continue
        parts := StrSplit(A_LoopField, "|~|")
        if (parts.MaxIndex() >= 3) {
            folder := parts[1]
            abbr := parts[2]
            text := StrReplace(parts[3], "``n", "`n")
            
            Snippets.Push({Folder: folder, Abbr: abbr, Text: text})
            
            if (!catSet.HasKey(folder)) {
                catSet[folder] := true
                Categories.Push(folder)
            }
            
            if (abbr != "" && abbr != "Без кода") {
                HotstringDB[abbr] := text
                Hotstring(":OX:" abbr, "TriggerSnippet")
                
                lat_abbr := ToLatin(abbr)
                if (lat_abbr != abbr) {
                    HotstringDB[lat_abbr] := text
                    Hotstring(":OX:" lat_abbr, "TriggerSnippet")
                }
            }
        }
    }
}

SaveDB() {
    global DBFile, Snippets
    FileDelete, %DBFile%
    For i, item in Snippets {
        safe_text := StrReplace(item.Text, "`n", "``n")
        FileAppend, % item.Folder "|~|" item.Abbr "|~|" safe_text "`n", %DBFile%, UTF-8
    }
}

LoadStats() {
    global StatsFile, UsageStats
    UsageStats := {}
    
    if !FileExist(StatsFile)
        return
    
    FileRead, content, *t %StatsFile%
    if (content = "")
        return
    
    ; Простой парсинг JSON-подобного формата
    content := StrReplace(content, "{", "")
    content := StrReplace(content, "}", "")
    content := StrReplace(content, """", "")
    
    Loop, Parse, content, `,
    {
        if (A_LoopField = "")
            continue
        pair := StrSplit(StrReplace(A_LoopField, " ", ""), ":")
        if (pair.MaxIndex() >= 2) {
            abbr := StrReplace(pair[1], " ", "")
            count := StrReplace(pair[2], " ", "")
            if (abbr != "" && count is number)
                UsageStats[abbr] := count
        }
    }
}

SaveStats() {
    global StatsFile, UsageStats
    
    json := "{"
    first := true
    For abbr, count in UsageStats {
        if (!first)
            json .= ","
        json .= """" abbr """:" count
        first := false
    }
    json .= "}"
    
    FileDelete, %StatsFile%
    FileAppend, %json%, %StatsFile%, UTF-8
}

ReloadDB() {
    ; Пересоздание hotstrings
    for abbr, text in HotstringDB {
        Hotstring(":OX:" abbr, "TriggerSnippet", Off)
    }
    
    LoadDB()
}

RefreshUI() {
    ; Обновление списка категорий
    GuiControl, Manager:, CatList, |% GetCategoriesStr()
    
    ; Обновление списка сниппетов
    LV_Delete()
    CurrentViewMap := []
    
    Gui, Manager:Submit, NoHide
    selectedCat := CatList
    
    For idx, item in Snippets {
        if (selectedCat = "" || item.Folder = selectedCat) {
            CurrentViewMap.Push(idx)
            preview := StrReplace(item.Text, "`n", " ")
            if (StrLen(preview) > 35)
                preview := SubStr(preview, 1, 35) "..."
            usageCount := UsageStats.HasKey(item.Abbr) ? UsageStats[item.Abbr] : 0
            LV_Add("", item.Abbr, preview, usageCount)
        }
    }
    
    ; Обновление статус бара
    SB_SetText("Шаблонов: " . Snippets.Length() . " | Категорий: " . Categories.Length(), 1)
}

; ==================================================================
; ФУНКЦИИ ЭКСПОРТА/ИМПОРТА
; ==================================================================
ExportToJSON(path) {
    json := "["
    first := true
    For i, item in Snippets {
        if (!first)
            json .= ","
        
        escapedText := StrReplace(item.Text, "\", "\\")
        escapedText := StrReplace(escapedText, """", "\""")
        escapedText := StrReplace(escapedText, "`n", "\n")
        escapedText := StrReplace(escapedText, "`r", "\r")
        escapedText := StrReplace(escapedText, "`t", "\t")
        
        json .= "{"
        json .= """folder"":""" item.Folder ""","
        json .= """abbr"":""" item.Abbr ""","
        json .= """text"":""" escapedText """"
        json .= "}"
        first := false
    }
    json .= "]"
    
    FileDelete, %path%
    FileAppend, %json%, %path%, UTF-8
}

ExportToCSV(path) {
    csv := "Folder,Abbr,Text`n"
    For i, item in Snippets {
        escapedText := StrReplace(item.Text, """", """""")
        if (InStr(escapedText, ",") || InStr(escapedText, "`n"))
            escapedText := """" escapedText """"
        csv .= item.Folder "," item.Abbr "," escapedText "`n"
    }
    
    FileDelete, %path%
    FileAppend, %csv%, %path%, UTF-8
}

ExportToTXT(path) {
    txt := ""
    currentFolder := ""
    For i, item in Snippets {
        if (item.Folder != currentFolder) {
            txt .= "`n=== " item.Folder " ===`n"
            currentFolder := item.Folder
        }
        txt .= "[" item.Abbr "]: " item.Text "`n`n"
    }
    
    FileDelete, %path%
    FileAppend, %txt%, %path%, UTF-8
}

ImportFromJSON(path) {
    FileRead, content, *t %path%
    
    ; Упрощенный парсинг JSON
    content := StrReplace(content, "[", "")
    content := StrReplace(content, "]", "")
    content := StrReplace(content, " ", "")
    
    ; Разделение на объекты
    objects := StrSplit(content, "},{")
    
    For i, obj in objects {
        obj := StrReplace(obj, "{", "")
        obj := StrReplace(obj, "}", "")
        
        folder := ExtractJSONValue(obj, "folder")
        abbr := ExtractJSONValue(obj, "abbr")
        text := ExtractJSONValue(obj, "text")
        
        ; Обратное экранирование
        text := StrReplace(text, "\n", "`n")
        text := StrReplace(text, "\r", "`r")
        text := StrReplace(text, "\t", "`t")
        text := StrReplace(text, "\\", "\")
        
        if (folder != "" && abbr != "" && text != "") {
            ; Проверка на дубликат
            exists := false
            For idx, item in Snippets {
                if (item.Abbr = abbr) {
                    exists := true
                    break
                }
            }
            
            if (!exists) {
                Snippets.Push({Folder: folder, Abbr: abbr, Text: text})
                
                if (!Categories.Contains(folder))
                    Categories.Push(folder)
            }
        }
    }
}

ImportFromCSV(path) {
    FileRead, content, *t %path%
    
    Loop, Parse, content, `n, `r
    {
        if (A_LoopField = "" || InStr(A_LoopField, "Folder,Abbr,Text"))
            continue
            
        ; Простой парсинг CSV (не поддерживает кавычки внутри полей)
        parts := StrSplit(A_LoopField, ",", """")
        if (parts.MaxIndex() >= 3) {
            folder := StrReplace(parts[1], """", "")
            abbr := StrReplace(parts[2], """", "")
            text := StrReplace(parts[3], """", "")
            text := StrReplace(text, """""", """")
            
            if (folder != "" && abbr != "") {
                exists := false
                For idx, item in Snippets {
                    if (item.Abbr = abbr) {
                        exists := true
                        break
                    }
                }
                
                if (!exists) {
                    Snippets.Push({Folder: folder, Abbr: abbr, Text: text})
                    
                    if (!Categories.Contains(folder))
                        Categories.Push(folder)
                }
            }
        }
    }
}

ImportFromTXT(path) {
    FileRead, content, *t %path%
    currentFolder := "Импортировано"
    
    Loop, Parse, content, `n, `r
    {
        line := A_LoopField
        
        ; Проверка на заголовок категории
        if RegExMatch(line, "=== (.+) ===", match) {
            currentFolder := match1
            continue
        }
        
        ; Проверка на шаблон [abbr]: text
        if RegExMatch(line, "\[(.+)\]: (.+)", match) {
            abbr := match1
            text := match2
            
            if (abbr != "") {
                exists := false
                For idx, item in Snippets {
                    if (item.Abbr = abbr) {
                        exists := true
                        break
                    }
                }
                
                if (!exists) {
                    Snippets.Push({Folder: currentFolder, Abbr: abbr, Text: text})
                    
                    if (!Categories.Contains(currentFolder))
                        Categories.Push(currentFolder)
                }
            }
        }
    }
}

ExtractJSONValue(obj, key) {
    pattern := """" key """:"""
    pos := InStr(obj, pattern)
    if (pos = 0)
        return ""
    
    start := pos + StrLen(pattern)
    rest := SubStr(obj, start)
    
    ; Поиск конца значения
    end := 1
    while (end <= StrLen(rest)) {
        char := SubStr(rest, end, 1)
        if (char = ",")
            break
        if (char = "}")
            break
        end++
    }
    
    value := SubStr(rest, 1, end - 1)
    value := StrReplace(value, """", "")
    return value
}

CreateDefaultDB() {
    global DBFile
    DefaultDB =
    (LTrim
    Приветствие|~|приве|~|Здравствуйте! Проверяю информацию по вашему вопросу. Ожидайте, пожалуйста, скоро предоставлю ответ.
    Приветствие|~|здрав|~|Здравствуйте! Как я могу вам помочь?
    Приветствие|~|прив2|~|Здравствуйте. Проверяю информацию, ожидайте. 
    Дополнительные вопросы|~|ещевоп|~|Есть ли у вас какие-либо еще вопросы?
    Дополнительные вопросы|~|подсказ|~|Могу ли я ещё что-то вам подсказать?
    Дополнительные вопросы|~|остались|~|Может быть, у вас остались еще вопросы?
    Дополнительные вопросы|~|полезным|~|Могу ли я ещё быть чем-то полезным?
    Дополнительные вопросы|~|будут|~|Будут ещё вопросы, с чем могу помочь?
    Прощание|~|прощание|~|Спасибо, что обратились к нам, мы всегда готовы помочь вам в будущем. Если у вас возникнут вопросы, пожалуйста, пишите нам. Всего хорошего!
    Режим ожидания|~|ро1|~|Спасибо, что ждёте. Я всё ещё уточняю детали для вас.
    Режим ожидания|~|ро2|~|Я понимаю, что ожидание может быть неудобным. Не волнуйтесь, я рядом и держу ваш вопрос на контроле.
    Режим ожидания|~|ро3|~|Извините за задержку. Мне нужно ещё немного времени — я всё ещё здесь и продолжаю работать над вашим вопросом.
    Режим ожидания|~|ро4|~|Понимаю, насколько для вас важно решить этот вопрос. Я с вами и делаю всё возможное, чтобы помочь как можно скорее.
    Режим ожидания|~|ро5|~|Спасибо за ваше терпение. Ваш вопрос не остаётся без внимания — я продолжаю проверять всё необходимое.
    Режим ожидания|~|ро6|~|Приношу извинения за длительное ожидание. Я всё ещё с вами и слежу за процессом решения вашего вопроса.
    Режим ожидания|~|ро7|~|Понимаю, что ожидание затянулось. Я здесь и держу ситуацию под контролем. Обязательно доведу решение вашего вопроса до конца.
    Режим ожидания|~|ро8|~|Спасибо, что остаётесь со мной. Осталось совсем немного, и я скоро вернусь к вам с ответом.
    Режим ожидания|~|фин1|~|Спасибо за ожидание! Я уточнил информацию и готов вам ответить.
    Режим ожидания|~|впу|~|Благодарю за терпение! Всё проверено, и вот, что удалось узнать:
    Режим ожидания|~|прив|~|Здравствуйте. В связи с повышенной нагрузкой возможны задержки с ответом. Прошу вас ожидать в чате, я скоро к вам вернусь.
    Режим ожидания|~|овч|~|Оставайтесь в чате, проверяю информацию.
    Режим ожидания|~|чемп|~|Готов вас выслушать. Чем могу помочь?
    Режим ожидания|~|счп|~|Спасибо, что подождали. 
    Режим ожидания|~|сзо|~|Спасибо за ожидание. 
    Режим ожидания|~|бзо|~|Благодарю вас за ожидание.
    Режим ожидания|~|пио|~|Проверяю информацию. Ожидайте.
    Режим ожидания|~|ндп|~|Мне нужно чуть больше времени, чтобы разобраться с вашим вопросом. Ожидайте, пожалуйста, я скоро вернусь с чётким и подробным ответом. Спасибо за понимание!
    Режим ожидания|~|бпи|~|Благодарю за предоставленную информацию. Пожалуйста, подождите, пока я проверю данные.
    Режим ожидания|~|спио|~|Сейчас проверю информацию и постараюсь помочь вам в решении данного вопроса. Прошу ожидать некоторое время.
    Режим ожидания|~|нсклллл|~|Сейчас я одновременно работаю с несколькими клиентами, чтобы всем помочь максимально быстро. Пожалуйста, ожидайте совсем чуть-чуть — я скоро вернусь к вам с ответом!
    Режим ожидания|~|бпии|~|Спасибо за информацию! Сейчас я проверяю данные, и совсем скоро вернусь с ответом. Ожидайте, пожалуйста, это займёт немного времени.
    Режим ожидания|~|бзу|~|Благодарю за уточнение.
    Режим ожидания|~|утдеп|~|Благодарю, что подождали. Уточните, пожалуйста: ``n1. Дату и время пополнения по МСК. ``n2. На какую сумму вы совершили пополнение.``n3. Какой платежный метод вы использовали.
    Бонус|~|пбонус|~|Чтобы получить бонус, пожалуйста, свяжитесь с нами после того, как увидите, что ваш депозит зачислен на баланс.
    Бонус|~|обонус|~|Просьба обратиться по поводу бонуса после того, как депозит будет зачислен на баланс.
    Бонус|~|убонус|~|Уточните, пожалуйста, был ли у вас активирован бонус при пополнении?
    Бонус|~|5дн|~|Стандартный срок рассмотрения заявок — в течение 5 рабочих дней. Пожалуйста, ожидайте, как только будет результат, мы сразу вас уведомим.
    Вывод средств|~|выв1|~|Вижу, что ваша заявка находится в работе. Срок обработки по ней может составить до ____ суток с момента создания последней.
    Депозит|~|инфо24|~|Пополнение может быть зачислено в течение 24 часов, пожалуйста, ожидайте. 
    Депозит|~|чекпдф|~|Отправьте, пожалуйста, чек пополнения в PDF-формате.
    Авторизация|~|неавт1|~|Вы обращаетесь с не авторизованного аккаунта. Пожалуйста, предоставьте информацию, которая поможет найти ваш профиль, например, почту или номер телефона.
    Аптечка|~|скрин|~|Отправьте, пожалуйста, скриншот ошибки. Он нужен для рассмотрения ситуации.
    Колл-центр|~|кц|~|Мы можем передать запрос на звонок, но оператор предоставит вам ту же информацию, что и я в чате. Скажите, пожалуйста, будет ли удобнее продолжить общение в чате или все-таки оформить запрос на звонок?
    Тикет|~|тик1|~|Заявка находится в обработке. Ожидайте, пожалуйста, получения ответа на вашу почту или поступление средств в ближайшее время.
    Тикет|~|24ч|~|Благодарим за терпение! Зачисление средств на баланс может занять до 24 часов, хотя в большинстве случаев это происходит за несколько минут.
    Сокращения|~|Как я|~|Как я вижу, 
    Сокращения|~|Уп|~|Уточните, пожалуйста, 
    Сокращения|~|Пп|~|Подскажите, пожалуйста, 
    Сокращения|~|сзи|~|Спасибо за информацию. 
    Сокращения|~|рчбп|~|Рад, что был полезен. 
    Сокращения|~|бзпс|~|Благодарю за приятные слова. 
    Сокращения|~|жвпи|~|Желаю вам приятной игры. 
    )
    FileAppend, %DefaultDB%, %DBFile%, UTF-8
}

; ==================================================================
; АВТОЗАПУСК ПРИ СТАРТЕ СКРИПТА
; ==================================================================
; Показать уведомление о запуске
TrayTip, aText Pro Clone, Запущен!`nCtrl+W - Менеджер`nCtrl+Q - Поиск, 3, 1

return
