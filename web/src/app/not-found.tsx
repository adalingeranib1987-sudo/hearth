import Link from "next/link";
import { EmptyState } from "@/components/StateViews";

export default function NotFoundPage() {
  return (
    <div className="container-form page-section">
      <EmptyState
        title="Page not found"
        description="The page or community you’re looking for doesn’t exist or may have been moved."
        action={
          <>
            <Link href="/" className="btn btn-secondary">
              Go home
            </Link>
            <Link href="/discover" className="btn btn-primary">
              Discover communities
            </Link>
          </>
        }
      />
    </div>
  );
}
