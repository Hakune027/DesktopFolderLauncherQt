#include <QtTest>
#include <QStandardPaths>
#include <QDir>
#include <QUuid>
#include "FolderManager.h"
#include "FolderData.h"

class ModelTests : public QObject
{
    Q_OBJECT
private slots:
    void initTestCase()
    {
        QStandardPaths::setTestModeEnabled(true);
        m_dataDir = QDir::tempPath() + "/DeskFolderTests-"
                    + QUuid::createUuid().toString(QUuid::WithoutBraces);
        QVERIFY(QDir().mkpath(m_dataDir));
        qputenv("DESK_FOLDER_DATA_DIR", m_dataDir.toUtf8());
    }

    void cleanupTestCase()
    {
        qunsetenv("DESK_FOLDER_DATA_DIR");
        QDir(m_dataDir).removeRecursively();
    }

    void folderNamesAreValidatedAndUnique()
    {
        FolderManager manager;
        const int initial = manager.rowCount();
        manager.createFolder("   ");
        QCOMPARE(manager.rowCount(), initial);

        manager.createFolder("Codex Test Folder");
        QCOMPARE(manager.rowCount(), initial + 1);
        manager.createFolder("codex test folder");
        QCOMPARE(manager.rowCount(), initial + 1);
        manager.removeFolder(initial);
        QCOMPARE(manager.rowCount(), initial);
    }

    void modelRoleReturnsFolderObject()
    {
        FolderManager manager;
        manager.createFolder("Role Test Folder");
        const QModelIndex index = manager.index(manager.rowCount() - 1, 0);
        QObject *object = manager.data(index, FolderManager::FolderRole).value<QObject *>();
        QVERIFY(qobject_cast<FolderData *>(object));
        manager.removeFolder(index.row());
    }

    void folderCanBeRenamedAndNameRemainsUnique()
    {
        FolderManager manager;
        manager.createFolder("Rename Source");
        manager.createFolder("Rename Existing");
        auto *folder = qobject_cast<FolderData *>(manager.folderAt(manager.rowCount() - 2));
        QVERIFY(folder);

        QVERIFY(manager.renameFolder(folder->folderId(), "  Renamed Folder  "));
        QCOMPARE(folder->name(), QString("Renamed Folder"));
        QVERIFY(!manager.renameFolder(folder->folderId(), "rename existing"));
        QCOMPARE(folder->name(), QString("Renamed Folder"));
        QVERIFY(!manager.renameFolder(folder->folderId(), "   "));

        manager.removeFolder(manager.rowCount() - 1);
        manager.removeFolder(manager.rowCount() - 1);
    }

    void newFolderUsesSavedDefaults()
    {
        FolderManager manager;
        manager.setDefaultGridColumns(4);
        manager.setDefaultGridRows(3);
        manager.setDefaultIconSize(72);
        manager.setDefaultIconSpacing(44);
        manager.setDefaultEdgePadding(28);
        manager.setDefaultOverflowMode(true);
        manager.setDefaultFrostedGlass(true);
        manager.createFolder("Defaults Test Folder");

        auto *folder = qobject_cast<FolderData *>(manager.folderAt(manager.rowCount() - 1));
        QVERIFY(folder);
        QCOMPARE(folder->gridColumns(), 4);
        QCOMPARE(folder->gridRows(), 3);
        QCOMPARE(folder->iconSize(), 72);
        QCOMPARE(folder->iconSpacing(), 44);
        QCOMPARE(folder->edgePadding(), 28);
        QVERIFY(folder->overflowMode());
        QVERIFY(folder->frostedGlass());
        manager.removeFolder(manager.rowCount() - 1);
    }

    void oneByOneGridIsAllowed()
    {
        FolderManager manager;
        manager.setDefaultGridColumns(1);
        manager.setDefaultGridRows(1);
        manager.createFolder("One Cell Folder");
        auto *folder = qobject_cast<FolderData *>(manager.folderAt(manager.rowCount() - 1));
        QVERIFY(folder);
        QCOMPARE(folder->gridColumns(), 1);
        QCOMPARE(folder->gridRows(), 1);
        manager.removeFolder(manager.rowCount() - 1);
    }

    void detailedDefaultEditorStaysInSync()
    {
        FolderManager manager;
        auto *defaults = qobject_cast<FolderData *>(manager.defaultFolderData());
        QVERIFY(defaults);
        defaults->setGridColumns(5);
        defaults->setGridRows(4);
        defaults->setIconSize(80);
        defaults->setDoubleClickToLaunch(true);
        defaults->setBackgroundOpacity(0.0);
        defaults->setBorderOpacity(0.35);
        QCOMPARE(manager.defaultGridColumns(), 5);
        QCOMPARE(manager.defaultGridRows(), 4);
        QCOMPARE(manager.defaultIconSize(), 80);

        manager.createFolder("Synced Defaults Folder");
        auto *folder = qobject_cast<FolderData *>(manager.folderAt(manager.rowCount() - 1));
        QVERIFY(folder);
        QCOMPARE(folder->gridColumns(), 5);
        QCOMPARE(folder->gridRows(), 4);
        QCOMPARE(folder->iconSize(), 80);
        QVERIFY(folder->doubleClickToLaunch());
        QCOMPARE(folder->backgroundOpacity(), 0.0);
        QCOMPARE(folder->borderOpacity(), 0.35);
        manager.removeFolder(manager.rowCount() - 1);
    }

    void lnkWithoutFilesystemTargetCanBeAddedAndReloaded()
    {
        // A .lnk file with no valid target mimics a PIDL-backed Store app shortcut
        // where QFileInfo::exists() returns false on Windows even though the .lnk
        // file itself exists on disk.
        const QString lnkPath = QDir(m_dataDir).filePath(QStringLiteral("StoreApp.lnk"));
        QFile lnkFile(lnkPath);
        QVERIFY(lnkFile.open(QIODevice::WriteOnly));
        lnkFile.write("L\0\0\0", 4);
        lnkFile.close();

        FolderManager manager;
        manager.createFolder("Shortcut Test Folder");
        auto *folder = qobject_cast<FolderData *>(manager.folderAt(manager.rowCount() - 1));
        QVERIFY(folder);

        folder->addFile(lnkPath);
        QCOMPARE(folder->itemCount(), 1);

        folder->items()->load();
        QCOMPARE(folder->itemCount(), 1);
        manager.removeFolder(manager.rowCount() - 1);
    }

    void moveItemReordersAcrossCompactAndOverflowBoundary()
    {
        FolderManager manager;
        manager.setDefaultGridColumns(2);
        manager.setDefaultGridRows(1);
        manager.setDefaultOverflowMode(true);
        manager.createFolder("Overflow Drag Folder");
        auto *folder = qobject_cast<FolderData *>(manager.folderAt(manager.rowCount() - 1));
        QVERIFY(folder);

        QStringList paths;
        for (int i = 0; i < 3; ++i) {
            const QString filePath = QDir(m_dataDir).filePath(QStringLiteral("item_%1.txt").arg(i));
            QFile f(filePath);
            QVERIFY(f.open(QIODevice::WriteOnly));
            f.write("ok");
            f.close();
            paths.append(filePath);
            folder->addFile(filePath);
        }
        QCOMPARE(folder->itemCount(), 3);

        // Move item from overflow (index 2) into compact slot (index 0)
        folder->moveItem(2, 0);
        auto *first = qobject_cast<AppItem *>(folder->items()->itemAt(0));
        QVERIFY(first);
        QCOMPARE(first->name(), QStringLiteral("item_2"));

        // Move item from compact slot (index 0) back into overflow (index 2)
        folder->moveItem(0, 2);
        auto *last = qobject_cast<AppItem *>(folder->items()->itemAt(2));
        QVERIFY(last);
        QCOMPARE(last->name(), QStringLiteral("item_2"));

        manager.removeFolder(manager.rowCount() - 1);
    }

private:
    QString m_dataDir;
};

// FolderManager uses QStandardPaths and IconProvider uses QPixmap/QFileIconProvider,
// so tests require a QApplication (run headless via QT_QPA_PLATFORM=offscreen).
QTEST_MAIN(ModelTests)
#include "model_tests.moc"
