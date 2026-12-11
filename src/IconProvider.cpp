#include "IconProvider.h"

#include <QFileIconProvider>
#include <QFileInfo>
#include <QDir>
#include <QStandardPaths>
#include <QUrl>
#include <QCryptographicHash>
#include <QImage>
#include <QFile>

#ifdef Q_OS_WIN
#include <windows.h>
#include <shellapi.h>
#include <shobjidl.h>
#endif

namespace {
const QString &iconCachePath()
{
    static const QString path = [] {
        const QString cachePath = QStandardPaths::writableLocation(
            QStandardPaths::CacheLocation);
        if (!cachePath.isEmpty())
            QDir().mkpath(cachePath);
        return cachePath;
    }();
    return path;
}

QFileIconProvider &fileIconProvider()
{
    static QFileIconProvider provider;
    return provider;
}

#ifdef Q_OS_WIN
QString expandEnvPath(const wchar_t *rawPath)
{
    if (!rawPath || !rawPath[0])
        return {};
    wchar_t expanded[MAX_PATH * 2] = {};
    const DWORD len = ExpandEnvironmentStringsW(rawPath, expanded, MAX_PATH * 2);
    if (len > 0 && len < MAX_PATH * 2)
        return QString::fromWCharArray(expanded);
    return QString::fromWCharArray(rawPath);
}

QIcon iconFromHandle(HICON handle)
{
    if (!handle)
        return {};
    QIcon icon(QPixmap::fromImage(QImage::fromHICON(handle)));
    DestroyIcon(handle);
    return icon;
}

QIcon shellIconWithoutOverlay(const QFileInfo &fileInfo)
{
    QString iconSource = fileInfo.absoluteFilePath();
    int iconIndex = 0;

    if (fileInfo.suffix().compare(QStringLiteral("lnk"), Qt::CaseInsensitive) == 0) {
        IShellLinkW *shellLink = nullptr;
        if (SUCCEEDED(CoCreateInstance(CLSID_ShellLink, nullptr, CLSCTX_INPROC_SERVER,
                                       IID_IShellLinkW, reinterpret_cast<void **>(&shellLink)))) {
            IPersistFile *persistFile = nullptr;
            if (SUCCEEDED(shellLink->QueryInterface(IID_IPersistFile,
                                                    reinterpret_cast<void **>(&persistFile)))) {
                const std::wstring linkPath = QDir::toNativeSeparators(fileInfo.absoluteFilePath()).toStdWString();
                if (SUCCEEDED(persistFile->Load(linkPath.c_str(), STGM_READ))) {
                    wchar_t iconPath[MAX_PATH] = {};
                    if (SUCCEEDED(shellLink->GetIconLocation(iconPath, MAX_PATH, &iconIndex)) && iconPath[0]) {
                        iconSource = expandEnvPath(iconPath);
                    } else {
                        wchar_t targetPath[MAX_PATH] = {};
                        WIN32_FIND_DATAW findData = {};
                        if (SUCCEEDED(shellLink->GetPath(targetPath, MAX_PATH, &findData, SLGP_RAWPATH))
                            && targetPath[0]) {
                            iconSource = expandEnvPath(targetPath);
                            iconIndex = 0;
                        }
                    }
                }
                persistFile->Release();
            }
            shellLink->Release();
        }
    }

    HICON highResolutionIcon = nullptr;
    const std::wstring source = QDir::toNativeSeparators(iconSource).toStdWString();
    if (PrivateExtractIconsW(source.c_str(), iconIndex, 256, 256,
                             &highResolutionIcon, nullptr, 1, LR_DEFAULTCOLOR) > 0
        && highResolutionIcon) {
        return iconFromHandle(highResolutionIcon);
    }

    SHFILEINFOW shellInfo = {};
    const std::wstring nativePath = QDir::toNativeSeparators(iconSource).toStdWString();
    if (SHGetFileInfoW(nativePath.c_str(), 0, &shellInfo, sizeof(shellInfo),
                       SHGFI_ICON | SHGFI_LARGEICON) != 0 && shellInfo.hIcon)
        return iconFromHandle(shellInfo.hIcon);
    return {};
}
#endif
}

QString IconProvider::getIcon(const QString &filePath)
{
    const QFileInfo info(filePath);
    const QString &cachePath = iconCachePath();
    if (cachePath.isEmpty())
        return {};

    // For .lnk files, canonicalFilePath() resolves the target and returns an
    // empty string for PIDL-backed Store app shortcuts. Key on the .lnk path itself.
    QString identityPath = info.isSymLink()
        ? QDir::cleanPath(info.absoluteFilePath())
        : info.canonicalFilePath();
    if (identityPath.isEmpty())
        identityPath = QDir::cleanPath(info.absoluteFilePath());
    QByteArray cacheIdentity = identityPath.toUtf8();
    cacheIdentity.reserve(cacheIdentity.size() + 64);
    cacheIdentity.prepend(QByteArrayLiteral("high-resolution-icon-v3|"));
    cacheIdentity.append(QByteArray::number(info.lastModified().toMSecsSinceEpoch()));
    const QByteArray cacheKey = QCryptographicHash::hash(
        cacheIdentity,
        QCryptographicHash::Sha256).toHex();
    const QString savePath = QDir(cachePath).filePath(
        QString::fromLatin1(cacheKey) + QStringLiteral(".png"));

    if (QFileInfo::exists(savePath))
        return QUrl::fromLocalFile(savePath).toString();

    QIcon icon;
#ifdef Q_OS_WIN
    icon = shellIconWithoutOverlay(info);
#endif
    if (icon.isNull())
        icon = fileIconProvider().icon(info);

    if (icon.isNull() || !icon.pixmap(256, 256).save(savePath))
        return QString();

    return QUrl::fromLocalFile(savePath).toString();
}

bool IconProvider::removeCachedIcon(const QString &iconUrl)
{
    const QUrl url(iconUrl);
    const QString localPath = url.isLocalFile() ? url.toLocalFile() : iconUrl;
    if (localPath.isEmpty())
        return false;

    const QString cacheRoot = QDir::cleanPath(iconCachePath());
    const QString iconPath = QDir::cleanPath(QFileInfo(localPath).absoluteFilePath());
    const QString cachePrefix = cacheRoot + QDir::separator();

    // Only remove files generated inside this application's cache directory.
    // User-selected images and source application files must never be touched.
    if (!iconPath.startsWith(cachePrefix, Qt::CaseInsensitive)
        || QFileInfo(iconPath).suffix().compare(QStringLiteral("png"), Qt::CaseInsensitive) != 0) {
        return false;
    }

    return !QFileInfo::exists(iconPath) || QFile::remove(iconPath);
}
