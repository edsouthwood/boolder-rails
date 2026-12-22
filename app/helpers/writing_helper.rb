module WritingHelper
  WRITING_INPUT = "mt-1 block w-full rounded-md border-0 py-2 text-base text-gray-900 shadow-sm ring-1 ring-inset ring-gray-300 placeholder:text-gray-400 focus:ring-2 focus:ring-inset focus:ring-granite".freeze

  # One box that saves itself (article_editor_controller.js), with its prompt, how many
  # characters are left, and room for an error. rows: makes it a text area.
  def writing_box(record, field, label:, hint: nil, rows: nil, type: "text", placeholder: nil, limits: record.class::LIMITS)
    id = dom_id(record, field)
    options = { id: id, class: WRITING_INPUT, maxlength: limits.fetch(field), placeholder: placeholder,
                "aria-describedby": "#{id}_error",
                data: { field: field, action: "input->article-editor#typed blur->article-editor#left" } }
    input = rows ? text_area_tag(nil, record[field], options.merge(rows: rows, name: nil)) : tag.input(type: type, value: record[field], **options)

    tag.div(data: { box: true }) do
      safe_join([
        tag.div(class: "flex items-baseline justify-between gap-3") {
          label_tag(id, label, class: "text-base font-semibold text-granite") + tag.span(class: "shrink-0 text-xs text-muted", data: { counter: true })
        },
        (tag.p(hint, class: "text-sm text-muted") if hint),
        input,
        tag.p(class: "mt-1 text-sm text-red-700", id: "#{id}_error", role: "alert", data: { error: true })
      ].compact)
    end
  end
end
