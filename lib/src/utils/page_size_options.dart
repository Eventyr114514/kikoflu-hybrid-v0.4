/// 首页/列表分页允许的每页数量。
///
/// 只在这里定义一次，设置页、底部分页栏和 Provider 校验共用同一份列表，
/// 避免三处各写一套常量后逐渐漂移。
const List<int> kPageSizeOptions = <int>[20, 40, 60, 100];

const int kDefaultPageSize = 40;

bool isSupportedPageSize(int value) => kPageSizeOptions.contains(value);
