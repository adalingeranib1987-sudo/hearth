import styles from "./StateViews.module.css";

export function CardGridSkeleton({ count = 6 }: { count?: number }) {
  return (
    <div
      style={{
        display: "grid",
        gridTemplateColumns: "repeat(auto-fill, minmax(290px, 1fr))",
        gap: "20px",
      }}
      aria-busy="true"
      aria-label="Loading items"
    >
      {Array.from({ length: count }).map((_, idx) => (
        <div key={idx} className={styles.skeletonCard}>
          <div className="skeleton" style={{ height: "152px", width: "100%" }} />
          <div className="skeleton" style={{ height: "20px", width: "70%" }} />
          <div className="skeleton" style={{ height: "14px", width: "95%" }} />
          <div className="skeleton" style={{ height: "14px", width: "55%" }} />
          <div style={{ display: "flex", gap: "8px", marginTop: "6px" }}>
            <div className="skeleton" style={{ height: "24px", width: "68px", borderRadius: "999px" }} />
            <div className="skeleton" style={{ height: "24px", width: "80px", borderRadius: "999px" }} />
          </div>
        </div>
      ))}
    </div>
  );
}

export function ListSkeleton({ rows = 4 }: { rows?: number }) {
  return (
    <div
      style={{ display: "flex", flexDirection: "column", gap: "12px" }}
      aria-busy="true"
      aria-label="Loading list"
    >
      {Array.from({ length: rows }).map((_, idx) => (
        <div
          key={idx}
          className={styles.skeletonCard}
          style={{ flexDirection: "row", alignItems: "center", gap: "14px" }}
        >
          <div
            className="skeleton"
            style={{ width: "40px", height: "40px", borderRadius: "999px", flexShrink: 0 }}
          />
          <div style={{ flex: 1, display: "flex", flexDirection: "column", gap: "8px" }}>
            <div className="skeleton" style={{ height: "16px", width: "40%" }} />
            <div className="skeleton" style={{ height: "14px", width: "80%" }} />
          </div>
        </div>
      ))}
    </div>
  );
}
