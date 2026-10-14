#pragma once
#include <QSqlDatabase>
#include <QString>

namespace Store {

QSqlDatabase open(const QString &connectionName);

void prune(QSqlDatabase &db);

}
