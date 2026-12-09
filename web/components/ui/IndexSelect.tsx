"use client";

import { useId } from "react";

export interface IndexSelectOption {
  value: string;
  label: string;
  count?: number;
}

/**
 * Index field from docs/07-style-guide.md: a mono caps label over a native
 * select on a hairline rule. The native element keeps keyboard and screen
 * reader behavior; only its frame is restyled.
 */
export function IndexSelect({
  label,
  value,
  onChange,
  options,
  emptyLabel,
  emptyCount,
}: {
  label: string;
  value: string;
  onChange: (value: string) => void;
  options: IndexSelectOption[];
  /** Label of the "no filter" option with value "". Omit for a plain choice. */
  emptyLabel?: string;
  emptyCount?: number;
}) {
  const id = useId();
  const active = emptyLabel !== undefined && value !== "";

  return (
    <div className="index-field">
      <label htmlFor={id} className="index-label">
        {label}
      </label>
      <span className="index-control">
        <select
          id={id}
          value={value}
          data-active={active}
          onChange={(e) => onChange(e.target.value)}
          className="index-select"
        >
          {emptyLabel !== undefined && (
            <option value="">
              {emptyCount === undefined
                ? emptyLabel
                : `${emptyLabel} (${emptyCount})`}
            </option>
          )}
          {options.map((item) => (
            <option key={item.value} value={item.value}>
              {item.count === undefined
                ? item.label
                : `${item.label} (${item.count})`}
            </option>
          ))}
        </select>
        <svg
          aria-hidden="true"
          viewBox="0 0 9 6"
          className="index-caret"
          fill="none"
          stroke="currentColor"
          strokeWidth="1.2"
        >
          <path d="M0.5 0.75 4.5 4.75 8.5 0.75" />
        </svg>
      </span>
    </div>
  );
}
