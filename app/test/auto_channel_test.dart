import 'package:flutter_test/flutter_test.dart';
import 'package:out_of_cocoon/core/auto_channel.dart';
import 'package:out_of_cocoon/data/models.dart';

void main() {
  test('classifies topic channels from title/excerpt keywords', () {
    expect(classifyChannelForText(title: 'A股缩量行情复盘，仓位怎么调'), '财经');
    expect(classifyChannelForText(title: 'DeepSeek 大模型与芯片算力'), '科技');
    expect(classifyChannelForText(title: '考研数学复习笔记'), '学习');
    expect(classifyChannelForText(title: '电动车开箱与日常通勤'), '生活');
    expect(classifyChannelForText(title: '国际新闻与政策解读'), '社会');
    expect(classifyChannelForText(title: '新电影票房与影评'), '娱乐');
    expect(classifyChannelForText(title: 'hello world'), '未分类');
    expect(classifyChannelForText(title: '随便标题', excerpt: '聊聊基金和ETF'), '财经');
  });

  test('manual channel takes precedence over auto classification', () {
    expect(resolveChannel(preferredChannel: '我的频道', title: 'A股行情'), '我的频道');
    expect(resolveChannel(preferredChannel: '未分类', title: 'A股行情'), '财经');
    expect(resolveChannel(title: 'A股行情'), '财经');
  });

  test('ReadHubItem.fromJson auto-classifies 未分类 items', () {
    final auto = ReadHubItem.fromJson({
      'id': 'i1',
      'title': 'DeepSeek 大模型发布',
      'url': 'https://www.zhihu.com/p/1',
      'type': 'article',
      'source': '作者',
    });
    expect(auto.channel, '科技');

    final manual = ReadHubItem.fromJson({
      'id': 'i2',
      'title': 'DeepSeek 大模型发布',
      'url': 'https://www.zhihu.com/p/2',
      'type': 'article',
      'source': '作者',
      'channel': '自定义',
    });
    expect(manual.channel, '自定义');
  });
}
