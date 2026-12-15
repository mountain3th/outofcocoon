import type { ItemType } from './config.js';
import {
  escapeHtml,
  formatDateLabel,
  formatDateTime,
  safeUrl,
  textToHtml,
  truncate,
} from './html.js';

export interface DigestItemView {
  id: string;
  title: string;
  url: string;
  type: ItemType;
  author: string;
  publishedAt: string;
  excerpt: string;
  sourceName: string;
}

export interface DigestView {
  dateLabel: string;
  generatedAt: string;
  timezone: string;
  items: DigestItemView[];
  totalPending: number;
  summary: string | null;
  summaryError: string | null;
  feedErrors: string[];
}

const TYPE_META: Record<ItemType, { label: string; color: string; background: string }> = {
  answer: { label: '回答', color: '#1d4ed8', background: '#dbeafe' },
  article: { label: '文章', color: '#6d28d9', background: '#ede9fe' },
  pin: { label: '想法', color: '#047857', background: '#d1fae5' },
  question: { label: '提问', color: '#b45309', background: '#fef3c7' },
  video: { label: '视频', color: '#0f766e', background: '#ccfbf1' },
  dynamic: { label: '动态', color: '#0369a1', background: '#e0f2fe' },
  other: { label: '链接', color: '#475569', background: '#e2e8f0' },
};

export function typeLabel(type: ItemType): string {
  return TYPE_META[type].label;
}

export function renderSubject(view: DigestView): string {
  const count = view.items.length;
  return `ReadHub · ${view.dateLabel} · ${count} 条新动态`;
}

function grouped(items: DigestItemView[]): Array<[string, DigestItemView[]]> {
  const map = new Map<string, DigestItemView[]>();
  for (const item of items) {
    const key = item.sourceName || item.author;
    const list = map.get(key);
    if (list) list.push(item);
    else map.set(key, [item]);
  }
  return [...map.entries()];
}

function introText(view: DigestView): string {
  if (view.summary) return view.summary;
  if (view.items.length === 0) return '今天没有新的更新。';
  const disabled = view.summaryError ? /not configured|disabled/i.test(view.summaryError) : false;
  const note = disabled
    ? '（LLM 综述未启用，本次先列出原文。）'
    : view.summaryError
      ? '（LLM 综述暂不可用，本次先列出原文。）'
      : '';
  return `今天共 ${view.items.length} 条新动态。${note}`;
}

function excerptOf(item: DigestItemView): string {
  const excerpt = item.excerpt.trim();
  if (item.title && excerpt.startsWith(item.title)) {
    return excerpt.slice(item.title.length).trim();
  }
  return excerpt;
}

export function renderText(view: DigestView): string {
  const lines: string[] = [];
  lines.push(`ReadHub · ${view.dateLabel}`);
  lines.push('');
  lines.push(introText(view));
  if (view.items.length > 0) {
    lines.push('');
    lines.push(`今日原文（${view.items.length} 条）`);
    lines.push('');
    view.items.forEach((item, index) => {
      const url = safeUrl(item.url) ?? item.url;
      lines.push(`${index + 1}. [${typeLabel(item.type)}] ${item.title}`);
      lines.push(`   ${item.author} · ${formatDateTime(new Date(item.publishedAt), view.timezone)}`);
      const excerpt = excerptOf(item);
      if (excerpt) lines.push(`   ${truncate(excerpt, 160)}`);
      lines.push(`   ${url}`);
      lines.push('');
    });
  }
  if (view.totalPending > view.items.length) {
    lines.push(`另有 ${view.totalPending - view.items.length} 条未展示，将在下次推送。`);
    lines.push('');
  }
  if (view.feedErrors.length > 0) {
    lines.push('部分来源本次抓取失败：');
    for (const failure of view.feedErrors) lines.push(`- ${failure}`);
    lines.push('');
  }
  lines.push('--');
  lines.push(`由 ReadHub 自动生成 · ${view.generatedAt}`);
  return lines.join('\n');
}

function preheader(view: DigestView): string {
  const first = view.items[0]?.title ?? introText(view);
  return truncate(`${view.items.length} 条更新：${first}`, 100);
}

export function renderHtml(view: DigestView): string {
  const font =
    "-apple-system,BlinkMacSystemFont,'Segoe UI','PingFang SC','Hiragino Sans GB','Microsoft YaHei',sans-serif";
  const summaryHtml = textToHtml(introText(view));
  const itemRows = grouped(view.items)
    .map(([sourceName, items]) => {
      const cards = items
        .map((item) => {
          const meta = TYPE_META[item.type];
          const url = safeUrl(item.url) ?? '#';
          return `
        <tr>
          <td style="padding:18px 24px;border-top:1px solid #e8edf3;">
            <div style="margin:0 0 8px 0;font-size:15px;line-height:1.55;">
              <span style="display:inline-block;padding:2px 7px;margin-right:6px;border-radius:4px;background:${meta.background};color:${meta.color};font-size:11px;font-weight:600;vertical-align:1px;">${meta.label}</span>
              <a href="${escapeHtml(url)}" target="_blank" rel="noopener" style="color:#0f172a;text-decoration:none;font-weight:600;">${escapeHtml(item.title)}</a>
            </div>
            <div style="margin:0 0 8px 0;font-size:12px;color:#64748b;">${escapeHtml(item.author)} · ${escapeHtml(formatDateTime(new Date(item.publishedAt), view.timezone))}</div>
            ${
              excerptOf(item)
                ? `<div style="margin:0 0 10px 0;font-size:13px;line-height:1.7;color:#475569;">${escapeHtml(truncate(excerptOf(item), 200))}</div>`
                : ''
            }
            <a href="${escapeHtml(url)}" target="_blank" rel="noopener" style="font-size:12px;color:#2563eb;text-decoration:none;">阅读原文 →</a>
          </td>
        </tr>`;
        })
        .join('');
      return `
        <tr>
          <td style="padding:16px 24px 6px 24px;background:#f8fafc;border-top:1px solid #e8edf3;">
            <div style="font-size:12px;font-weight:600;letter-spacing:0.02em;color:#64748b;">${escapeHtml(sourceName)}</div>
          </td>
        </tr>
        ${cards}`;
    })
    .join('');

  const overflow =
    view.totalPending > view.items.length
      ? `<tr><td style="padding:14px 24px;font-size:12px;color:#64748b;border-top:1px solid #e8edf3;">另有 ${view.totalPending - view.items.length} 条未展示，将在下次推送。</td></tr>`
      : '';

  const failures =
    view.feedErrors.length > 0
      ? `<tr><td style="padding:14px 24px;font-size:12px;color:#b45309;background:#fffbeb;border-top:1px solid #fde68a;">部分来源本次抓取失败：${escapeHtml(view.feedErrors.join('；'))}</td></tr>`
      : '';

  const countText = view.items.length === 0 ? '今日无更新' : `${view.items.length} 条新动态`;
  const summaryDisabled = view.summaryError ? /not configured|disabled/i.test(view.summaryError) : false;
  const fallbackNote =
    view.summaryError && view.items.length > 0
      ? `<tr><td style="padding:0 24px 14px 24px;font-size:11px;color:#94a3b8;">${
          summaryDisabled ? '本次未启用 LLM 综述，仅列出原文。' : '本次综述生成失败，已为你保留原文列表。'
        }</td></tr>`
      : '';

  return `<!doctype html>
<html lang="zh-CN">
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width,initial-scale=1" />
<meta name="color-scheme" content="light dark" />
<title>ReadHub · ${escapeHtml(view.dateLabel)}</title>
</head>
<body style="margin:0;padding:0;background:#eef2f7;">
<div style="display:none;max-height:0;overflow:hidden;opacity:0;color:transparent;">${escapeHtml(preheader(view))}</div>
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="background:#eef2f7;padding:24px 12px;">
  <tr>
    <td align="center">
      <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="max-width:640px;background:#ffffff;border-radius:12px;overflow:hidden;box-shadow:0 1px 3px rgba(15,23,42,0.08);font-family:${font};">
        <tr>
          <td style="padding:26px 24px 20px 24px;background:#0f172a;">
            <div style="font-size:12px;letter-spacing:0.16em;text-transform:uppercase;color:#94a3b8;">Private Information Feed</div>
            <div style="margin-top:6px;font-size:22px;font-weight:700;color:#ffffff;">ReadHub · ${escapeHtml(view.dateLabel)}</div>
            <div style="margin-top:8px;font-size:13px;color:#cbd5e1;">${escapeHtml(countText)} · 每日 19:00</div>
          </td>
        </tr>
        <tr>
          <td style="padding:22px 24px 20px 24px;">
            <div style="font-size:12px;font-weight:600;letter-spacing:0.08em;color:#94a3b8;margin-bottom:10px;">今日综述</div>
            <div style="font-size:14px;line-height:1.85;color:#1e293b;">${summaryHtml}</div>
          </td>
        </tr>
        ${fallbackNote}
        ${itemRows}
        ${overflow}
        ${failures}
        <tr>
          <td style="padding:20px 24px;border-top:1px solid #e8edf3;background:#f8fafc;font-size:11px;line-height:1.7;color:#94a3b8;">
            由 ReadHub 自动生成 · ${escapeHtml(view.generatedAt)}<br />
            数据来自自托管 RSSHub；原文链接指向知乎。
          </td>
        </tr>
      </table>
    </td>
  </tr>
</table>
</body>
</html>`;
}
