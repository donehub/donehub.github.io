{%- if theme.language_switcher and languages.length > 1 %}
  {# 底部语言切换已停用：节点保留在 DOM 中（pjax 的 selectors 依赖它做内容替换），
     仅隐藏，避免 pjax 切换时找不到元素而中断。 #}
  <div class="languages" style="display: none;">
    <label class="lang-select-label">
      <i class="fa fa-language"></i>
      <span>{{ language_name(page.lang) }}</span>
      <i class="fa fa-angle-up" aria-hidden="true"></i>
    </label>
    <select class="lang-select" data-canonical="">
      {% for language in languages %}
        <option value="{{ language }}" data-href="{{ i18n_path(language) }}" selected="">
          {{ language_name(language) }}
        </option>
      {% endfor %}
    </select>
  </div>
{%- endif %}
