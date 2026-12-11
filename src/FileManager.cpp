#include "FileManager.h"

#include <QFileInfo>
#include <QUrl>
#include <QDesktopServices>
#include <QJsonArray>
#include <QJsonObject>
#include <QJsonDocument>

#include <QFile>
#include <QDir>
#include <QPoint>
#include <QSet>
#include <QVector>

#include <QStandardPaths>
#include <QSaveFile>
#include <QJsonParseError>
#include <QLoggingCategory>
#include <algorithm>

#include "IconProvider.h"

#ifdef Q_OS_WIN
#include <windows.h>
#include <shlobj.h>
#include <shobjidl.h>
#include <shellapi.h>
#endif

namespace {
bool fileEntryExists(const QString &path)
{
    if (path.isEmpty())
        return false;
#ifdef Q_OS_WIN
    // QFileInfo::exists() dereferences .lnk files on Windows and returns false
    // for PIDL-backed Store app shortcuts or shortcuts with virtual/missing targets.
    const std::wstring nativePath = QDir::toNativeSeparators(path).toStdWString();
    if (GetFileAttributesW(nativePath.c_str()) != INVALID_FILE_ATTRIBUTES)
        return true;
#endif
    const QFileInfo info(path);
    return info.exists() || info.isSymLink();
}

bool iconIsReferencedByFolderConfig(const QString &iconUrl, const QString &foldersPath)
{
    const QFileInfoList configs = QDir(foldersPath).entryInfoList(
        {QStringLiteral("*.json")}, QDir::Files | QDir::Readable);
    for (const QFileInfo &config : configs) {
        QFile file(config.absoluteFilePath());
        if (!file.open(QIODevice::ReadOnly))
            continue;
        const QJsonDocument document = QJsonDocument::fromJson(file.readAll());
        if (!document.isArray())
            continue;
        for (const QJsonValue &value : document.array()) {
            if (value.toObject().value(QStringLiteral("icon")).toString() == iconUrl)
                return true;
        }
    }
    return false;
}

bool itemPathIsReferencedByFolderConfig(const QString &itemPath, const QString &foldersPath)
{
    const QFileInfoList configs = QDir(foldersPath).entryInfoList(
        {QStringLiteral("*.json")}, QDir::Files | QDir::Readable);
    for (const QFileInfo &config : configs) {
        QFile file(config.absoluteFilePath());
        if (!file.open(QIODevice::ReadOnly))
            continue;
        const QJsonDocument document = QJsonDocument::fromJson(file.readAll());
        for (const QJsonValue &value : document.array()) {
            if (QDir::cleanPath(value.toObject().value(QStringLiteral("path")).toString())
                    .compare(QDir::cleanPath(itemPath), Qt::CaseInsensitive) == 0)
                return true;
        }
    }
    return false;
}

void removeManagedShortcut(const QString &itemPath, const QString &foldersPath)
{
    QString dataDirectory = qEnvironmentVariable("DESK_FOLDER_DATA_DIR");
    if (dataDirectory.isEmpty())
        dataDirectory = QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation);
    const QString shortcutRoot = QDir::cleanPath(
        QDir(dataDirectory).filePath(QStringLiteral("shortcuts"))) + QDir::separator();
    const QString absolutePath = QDir::cleanPath(QFileInfo(itemPath).absoluteFilePath());
    if (absolutePath.startsWith(shortcutRoot, Qt::CaseInsensitive)
        && QFileInfo(absolutePath).suffix().compare(QStringLiteral("lnk"), Qt::CaseInsensitive) == 0
        && !itemPathIsReferencedByFolderConfig(absolutePath, foldersPath)) {
        QFile::remove(absolutePath);
    }
}

#ifdef Q_OS_WIN
bool openShortcutTargetLocation(const QString &shortcutPath)
{
    IShellLinkW *shellLink = nullptr;
    if (FAILED(CoCreateInstance(CLSID_ShellLink, nullptr, CLSCTX_INPROC_SERVER,
                                IID_PPV_ARGS(&shellLink))))
        return false;

    IPersistFile *persistFile = nullptr;
    bool opened = false;
    if (SUCCEEDED(shellLink->QueryInterface(IID_PPV_ARGS(&persistFile)))) {
        const std::wstring nativeShortcut = QDir::toNativeSeparators(shortcutPath).toStdWString();
        if (SUCCEEDED(persistFile->Load(nativeShortcut.c_str(), STGM_READ))) {
            wchar_t targetPath[MAX_PATH] = {};
            WIN32_FIND_DATAW findData = {};
            if (SUCCEEDED(shellLink->GetPath(targetPath, MAX_PATH, &findData, SLGP_RAWPATH))
                && targetPath[0] && QFileInfo::exists(QString::fromWCharArray(targetPath))) {
                const QString arguments = QStringLiteral("/select,\"%1\"").arg(
                    QDir::toNativeSeparators(QString::fromWCharArray(targetPath)));
                const std::wstring nativeArguments = arguments.toStdWString();
                opened = reinterpret_cast<INT_PTR>(ShellExecuteW(
                    nullptr, L"open", L"explorer.exe", nativeArguments.c_str(),
                    nullptr, SW_SHOWNORMAL)) > 32;
            }

            if (!opened) {
                PIDLIST_ABSOLUTE targetIdList = nullptr;
                if (SUCCEEDED(shellLink->GetIDList(&targetIdList)) && targetIdList) {
                    PIDLIST_ABSOLUTE parent = ILCloneFull(targetIdList);
                    PCUITEMID_CHILD child = ILFindLastID(targetIdList);
                    if (parent && child && ILRemoveLastID(parent))
                        opened = SUCCEEDED(SHOpenFolderAndSelectItems(parent, 1, &child, 0));
                    if (parent)
                        ILFree(parent);
                    CoTaskMemFree(targetIdList);
                }
            }
        }
        persistFile->Release();
    }
    shellLink->Release();

    if (!opened) {
        opened = reinterpret_cast<INT_PTR>(ShellExecuteW(
            nullptr, L"open", L"explorer.exe", L"shell:AppsFolder",
            nullptr, SW_SHOWNORMAL)) > 32;
    }
    return opened;
}
#endif
}

FileManager::FileManager(QObject *parent)
    : QAbstractListModel(parent)
{
}

int FileManager::rowCount(const QModelIndex &parent) const { return parent.isValid() ? 0 : m_items.size(); }

QVariant FileManager::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() < 0 || index.row() >= m_items.size() || role != ItemRole)
        return {};
    return QVariant::fromValue(static_cast<QObject *>(m_items.at(index.row())));
}

QHash<int, QByteArray> FileManager::roleNames() const { return {{ItemRole, "item"}}; }

void FileManager::setFolderInfo(
    const QString &folderId,
    const QString &folderName)
{
    if (m_folderId == folderId && m_folderName == folderName)
        return;
    m_folderId = folderId;
    m_folderName = folderName;
    m_dataPath.clear();
    m_legacyDataPath.clear();
}

void FileManager::setGridLayout(int horizontalGridSize, int verticalGridSize,
                                int columns, int rows, bool reflow)
{
    horizontalGridSize = qMax(40, horizontalGridSize);
    verticalGridSize = qMax(40, verticalGridSize);
    columns = qMax(1, columns);
    rows = qMax(1, rows);
    if (m_horizontalGridSize == horizontalGridSize
        && m_verticalGridSize == verticalGridSize
        && m_gridColumns == columns && m_gridRows == rows)
        return;
    m_horizontalGridSize = horizontalGridSize;
    m_verticalGridSize = verticalGridSize;
    m_gridColumns = columns;
    m_gridRows = rows;
    if (!reflow || m_items.isEmpty())
        return;
    for (int i = 0; i < m_items.size(); ++i) {
        m_items.at(i)->setX((i % m_gridColumns) * m_horizontalGridSize);
        m_items.at(i)->setY((i / m_gridColumns) * m_verticalGridSize);
    }
    save();
}

void FileManager::setAllowGaps(bool value)
{
    if (m_allowGaps == value)
        return;
    m_allowGaps = value;
    if (!m_allowGaps) {
        compactItems();
        save();
    }
}

void FileManager::setAllowOverflow(bool value)
{
    m_allowOverflow = value;
}

void FileManager::restoreLayoutSettings(int horizontalGridSize, int verticalGridSize,
                                        int columns, int rows, bool allowGaps,
                                        bool allowOverflow)
{
    m_horizontalGridSize = qMax(40, horizontalGridSize);
    m_verticalGridSize = qMax(40, verticalGridSize);
    m_gridColumns = qMax(1, columns);
    m_gridRows = qMax(1, rows);
    m_allowGaps = allowGaps;
    m_allowOverflow = allowOverflow;
}

void FileManager::compactItems()
{
    QList<AppItem *> ordered = m_items;
    std::sort(ordered.begin(), ordered.end(), [](const AppItem *left, const AppItem *right) {
        return left->y() == right->y() ? left->x() < right->x() : left->y() < right->y();
    });
    for (int i = 0; i < ordered.size(); ++i) {
        ordered.at(i)->setX((i % m_gridColumns) * m_horizontalGridSize);
        ordered.at(i)->setY((i / m_gridColumns) * m_verticalGridSize);
    }
}

QString FileManager::dataPath()
{
    if (!m_dataPath.isEmpty())
        return m_dataPath;

    QString dir = qEnvironmentVariable("DESK_FOLDER_DATA_DIR");
    if (dir.isEmpty())
        dir = QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation);

    const QString folderDir = QDir(dir).filePath(QStringLiteral("folders"));
    QDir().mkpath(folderDir);

    if (m_folderId.isEmpty())
    {
        m_dataPath = QDir(folderDir).filePath(QStringLiteral("legacy.json"));
    }
    else
    {
        m_dataPath = QDir(folderDir).filePath(m_folderId + QStringLiteral(".json"));
    }

    return m_dataPath;
}

QString FileManager::legacyDataPath()
{
    if (!m_legacyDataPath.isEmpty())
        return m_legacyDataPath;

    QString dir = qEnvironmentVariable("DESK_FOLDER_DATA_DIR");
    if (dir.isEmpty())
        dir = QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation);

    if (m_folderName.isEmpty())
    {
        return QString();
    }

    const QString oldIdPath = QDir(dir).filePath(m_folderId + QStringLiteral(".json"));
    m_legacyDataPath = !m_folderId.isEmpty() && QFile::exists(oldIdPath)
        ? oldIdPath
        : QDir(dir).filePath(m_folderName + QStringLiteral(".json"));
    return m_legacyDataPath;
}

void FileManager::addFile(QString path)
{
    if ((!m_allowOverflow && m_items.size() >= m_gridColumns * m_gridRows)
        || (m_allowOverflow && m_items.size() >= 144))
        return;

    if (path.startsWith("file:///"))
    {
        path =
            QUrl(path)
                .toLocalFile();
    }

    path = QDir::cleanPath(QFileInfo(path).absoluteFilePath());
    QFileInfo info(path);

    if (!fileEntryExists(path))
    {
        return;
    }

    // 防止重复添加

    for (AppItem *item : m_items)
    {
        if (item &&
            QString::compare(QDir::cleanPath(item->path()), path, Qt::CaseInsensitive) == 0)
        {
            return;
        }
    }

    QString iconPath =
        IconProvider::getIcon(path);

    // 自动找一个空闲网格位置
    const int maxCols = m_gridColumns;
    QSet<QPoint> occupiedPositions;
    occupiedPositions.reserve(m_items.size());
    for (const AppItem *existing : std::as_const(m_items)) {
        if (existing)
            occupiedPositions.insert(QPoint(existing->x(), existing->y()));
    }
    int newX = 0, newY = 0;
    bool found = false;

    for (int row = 0; !found; row++) {
        for (int col = 0; col < maxCols; col++) {
            const QPoint candidate(col * m_horizontalGridSize,
                                   row * m_verticalGridSize);
            if (!occupiedPositions.contains(candidate)) {
                newX = candidate.x();
                newY = candidate.y();
                found = true;
                break;
            }
        }
    }

    QString displayName = info.isDir() ? info.fileName() : info.completeBaseName();
    if (displayName.isEmpty())
        displayName = info.fileName();

    auto item =
        new AppItem(
            displayName,
            path,
            iconPath,
            this);
    item->setX(newX);
    item->setY(newY);

    beginInsertRows({}, m_items.size(), m_items.size());
    m_items.append(item);
    endInsertRows();

    if (!save()) {
        beginRemoveRows({}, m_items.size() - 1, m_items.size() - 1);
        m_items.removeLast();
        endRemoveRows();
        item->deleteLater();
        const QFileInfo currentConfig(dataPath());
        if (!iconIsReferencedByFolderConfig(iconPath, currentConfig.absolutePath()))
            IconProvider::removeCachedIcon(iconPath);
        return;
    }

    emit itemsChanged();
}

bool FileManager::save()
{

    QJsonArray array;

    for (AppItem *item : m_items)
    {
        if (!item)
            continue;

        QJsonObject json;

        json["name"] =
            item->name();

        json["path"] =
            item->path();

        json["icon"] =
            item->icon();

        json["x"] =
            item->x();

        json["y"] =
            item->y();

        array.append(json);
    }

    QJsonDocument doc(array);

    QSaveFile file(dataPath());

    if (file.open(QIODevice::WriteOnly))
    {

        if (file.write(doc.toJson()) < 0 || !file.commit()) {
            qWarning() << "Failed to save folder data:" << file.errorString();
            emit persistenceError(tr("无法保存文件夹数据：%1").arg(file.errorString()));
            return false;
        }
        return true;
    }
    qWarning() << "Failed to open folder data for writing:" << file.errorString();
    emit persistenceError(tr("无法写入文件夹数据：%1").arg(file.errorString()));
    return false;
}

QObject *FileManager::itemAt(int index) const
{
    return index >= 0 && index < m_items.size() ? m_items.at(index) : nullptr;
}

void FileManager::load()
{
    if (!m_items.isEmpty()) {
        beginResetModel();
        qDeleteAll(m_items);
        m_items.clear();
        endResetModel();
    }

    QString path = dataPath();

    QFile file(path);

    // 迁移: 如果 UUID 文件不存在, 尝试从旧版 name.json 复制
    if (!file.exists())
    {

        QString legacyPath =
            legacyDataPath();

        if (!legacyPath.isEmpty())
        {

            QFile legacyFile(legacyPath);

            if (legacyFile.exists())
            {

                // 复制旧数据到新路径
                legacyFile.copy(path);

                qDebug()
                    << "FileManager: 迁移数据"
                    << legacyPath
                    << "->"
                    << path;
            }
        }
    }

    // 重新打开(可能已从旧版迁移)
    if (!file.exists())
        return;

    if (!file.open(QIODevice::ReadOnly))
        return;

    QByteArray data =
        file.readAll();

    file.close();

    QJsonParseError error;
    QJsonDocument doc = QJsonDocument::fromJson(data, &error);
    if (error.error != QJsonParseError::NoError || !doc.isArray()) {
        qWarning() << "Invalid folder data, preserving file:" << path << error.errorString();
        QFile::copy(path, path + ".corrupt");
        return;
    }

    QJsonArray array =
        doc.array();

    // 跟踪已占用位置，解决冲突
    QSet<QPoint> occupied;
    occupied.reserve(array.size());
    const int maxCols = m_gridColumns;

    bool repairedData = false;
    beginResetModel();
    for (const QJsonValue &value : array)
    {

        QJsonObject obj =
            value.toObject();

        QString path =
            obj["path"].toString();

        QFileInfo info(path);

        if (!fileEntryExists(path)) {
            repairedData = true;
            continue;
        }

        QString icon =
            IconProvider::getIcon(path);
        if (icon != obj.value(QStringLiteral("icon")).toString())
            repairedData = true;

        int x = obj["x"].toInt();
        int y = obj["y"].toInt();

        // 检测位置冲突，冲突时自动找空位
        QPoint pos(x, y);
        if (occupied.contains(pos)) {
            repairedData = true;
            bool found = false;
            for (int row = 0; !found; row++) {
                for (int col = 0; col < maxCols; col++) {
                    QPoint candidate(col * m_horizontalGridSize,
                                     row * m_verticalGridSize);
                    if (!occupied.contains(candidate)) {
                        x = candidate.x();
                        y = candidate.y();
                        occupied.insert(candidate);
                        found = true;
                        break;
                    }
                }
            }
        } else {
            occupied.insert(pos);
        }

        QString displayName = info.isDir() ? info.fileName() : info.completeBaseName();
        if (displayName.isEmpty())
            displayName = info.fileName();

        auto item =
            new AppItem(
                displayName,
                path,
                icon,
                this);
        item->setX(x);
        item->setY(y);
        m_items.append(item);
    }

    endResetModel();
    emit itemsChanged();

    // 如果加载时有位置冲突被修正，持久化保存
    if (repairedData)
        save();
}

void FileManager::removeFile(int index)
{

    if (index < 0 ||
        index >= m_items.size())
    {
        return;
    }

    const QString removedIcon = m_items.at(index)->icon();
    const QString removedPath = m_items.at(index)->path();
    QVector<QPoint> originalPositions;
    originalPositions.reserve(m_items.size());
    for (const AppItem *item : std::as_const(m_items))
        originalPositions.append(QPoint(item->x(), item->y()));

    beginRemoveRows({}, index, index);
    AppItem *obj = m_items.takeAt(index);
    endRemoveRows();

    if (!m_allowGaps)
        compactItems();

    if (!save()) {
        beginInsertRows({}, index, index);
        m_items.insert(index, obj);
        endInsertRows();
        for (int i = 0; i < m_items.size(); ++i) {
            m_items.at(i)->setX(originalPositions.at(i).x());
            m_items.at(i)->setY(originalPositions.at(i).y());
        }
        emit itemsChanged();
        return;
    }

    obj->deleteLater();
    const QFileInfo currentConfig(dataPath());
    if (!iconIsReferencedByFolderConfig(removedIcon, currentConfig.absolutePath()))
        IconProvider::removeCachedIcon(removedIcon);
    removeManagedShortcut(removedPath, currentConfig.absolutePath());

    emit itemsChanged();
}

void FileManager::openLocation(QString path)
{

    QFileInfo info(path);

    if (!fileEntryExists(path))
        return;

#ifdef Q_OS_WIN
    if (info.suffix().compare(QStringLiteral("lnk"), Qt::CaseInsensitive) == 0
        && openShortcutTargetLocation(info.absoluteFilePath()))
        return;
#endif

    QDesktopServices::openUrl(

        QUrl::fromLocalFile(
            info.absolutePath())

    );
}

void FileManager::moveItem(
    int from,
    int to)
{

    if (from < 0 ||
        to < 0 ||
        from >= m_items.size() ||
        to >= m_items.size())
    {
        return;
    }

    if (from == to)
        return;

    const int destination = to > from ? to + 1 : to;
    beginMoveRows({}, from, from, {}, destination);
    m_items.move(from, to);
    endMoveRows();

    if (!save()) {
        beginResetModel();
        m_items.move(to, from);
        endResetModel();
        emit itemsChanged();
        return;
    }

    emit itemsChanged();
}

void FileManager::moveItemToPosition(int index, int x, int y)
{
    if (index < 0 || index >= m_items.size())
        return;
    QVector<QPoint> originalPositions;
    originalPositions.reserve(m_items.size());
    for (const AppItem *item : std::as_const(m_items))
        originalPositions.append(QPoint(item->x(), item->y()));
    AppItem *dragged = m_items.at(index);
    AppItem *target = nullptr;
    for (int i = 0; i < m_items.size(); ++i) {
        if (i != index && m_items.at(i)->x() == x && m_items.at(i)->y() == y) {
            target = m_items.at(i);
            break;
        }
    }
    const int oldX = dragged->x();
    const int oldY = dragged->y();
    dragged->setX(x);
    dragged->setY(y);
    if (target) {
        target->setX(oldX);
        target->setY(oldY);
    }
    if (!m_allowGaps)
        compactItems();
    if (!save()) {
        for (int i = 0; i < m_items.size(); ++i) {
            m_items.at(i)->setX(originalPositions.at(i).x());
            m_items.at(i)->setY(originalPositions.at(i).y());
        }
    }
}
