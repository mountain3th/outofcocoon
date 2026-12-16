const CHANNEL_KEYWORDS: Record<string, string[]> = {
  财经: [
    'A股', 'a股', '股票', '股市', '基金', 'ETF', 'etf', '指数', '上证', '深证', '创业板', '科创50', '科创',
    '仓位', '牛市', '熊市', '涨停', '跌停', '美联储', '加息', '降息', '汇率', '经济', '财报', '营收', '利润',
    '通胀', '债券', '国债', '黄金', '房价', '楼市', '银行', '保险', '证券', '投资', '行情', '板块', '缩量',
    '放量', '持仓', '空仓', '满仓', '散户', '主力', '北向', '港股', '美股', '纳斯达克', '标普', '消费', '医药',
    '新能源', '复利', '估值', '分红', '市值', 'IPO', 'ipo', '融资', '利率',
  ],
  科技: [
    'AI', 'ai', '人工智能', '大模型', '模型', '芯片', '半导体', '算力', 'DeepSeek', 'deepseek', 'GPT', 'gpt',
    'OpenAI', '苹果', 'iPhone', '华为', '小米', '手机', '电脑', '互联网', '编程', '代码', '开源', '算法',
    '机器人', '自动驾驶', '科技', '软件', '硬件', '数据', '云', '5G', '6G', '卫星', '火箭', '航天', '生物',
    '量子', '显卡', 'GPU', 'gpu', '服务器', '操作系统',
  ],
  学习: [
    '学习', '教程', '课程', '考试', '读书', '笔记', '知识', '英语', '数学', '物理', '化学', '历史', '哲学',
    '论文', '考研', '高考', '留学', '复习', '方法论', '思维', '书单', '阅读', '科普', '讲座', '课堂', '老师', '学生',
  ],
  生活: [
    '美食', '做饭', '菜谱', '旅行', '旅游', '摄影', '健康', '健身', '运动', '跑步', '汽车', '电动车', '头盔',
    '雨披', '家居', '装修', '宠物', '猫', '狗', '穿搭', '护肤', '日常', 'vlog', 'Vlog', '好物', '开箱', '手工',
    '露营', '徒步', '骑行', '咖啡', '茶', '烹饪', '减肥', '睡眠',
  ],
  社会: [
    '社会', '新闻', '政策', '国际', '战争', '选举', '政府', '法律', '法院', '警察', '事故', '民生', '城市',
    '交通', '地铁', '疫情', '医疗', '医保', '养老', '就业', '失业', '人口', '教育', '学校', '事件', '通报',
    '记者', '评论', '时评', '外交', '军事',
  ],
  娱乐: [
    '电影', '电视剧', '综艺', '动漫', '动画', '游戏', '音乐', '歌曲', '明星', '演员', '导演', '票房', '演唱会',
    '漫画', '小说', '番剧', '二次元', '电竞', '直播', '搞笑', '段子', '娱乐', '追剧', '影评',
  ],
};

function scoreText(text: string): string {
  if (!text) return '未分类';
  let bestChannel = '未分类';
  let bestScore = 0;
  for (const [channel, keywords] of Object.entries(CHANNEL_KEYWORDS)) {
    let score = 0;
    for (const keyword of keywords) {
      if (text.includes(keyword)) score += keyword.length >= 2 ? 2 : 1;
    }
    if (score > bestScore) {
      bestScore = score;
      bestChannel = channel;
    }
  }
  return bestScore > 0 ? bestChannel : '未分类';
}

export function classifyChannel(input: { title: string; excerpt?: string; source?: string }): string {
  const byTitle = scoreText(input.title);
  if (byTitle !== '未分类') return byTitle;
  const byExcerpt = scoreText(input.excerpt ?? '');
  if (byExcerpt !== '未分类') return byExcerpt;
  return scoreText(input.source ?? '');
}
