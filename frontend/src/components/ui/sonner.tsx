"use client";

import { useTheme } from "@/lib/theme";
import {
  CheckCircle2,
  CircleAlert,
  Info,
  Loader2,
  TriangleAlert,
} from "lucide-react";
import { Toaster as Sonner } from "sonner";

type ToasterProps = React.ComponentProps<typeof Sonner>;

/**
 * Global notifications: bottom centre, one dark surface in both themes, status
 * colour on the icon only. The look is in globals.css ([data-sonner-toast].docklift-toast).
 * No close button: a toast leaves on its own, pauses on hover and can be swiped away.
 */
const Toaster = ({ ...props }: ToasterProps) => {
  const { theme = "system" } = useTheme();

  return (
    <Sonner
      theme={theme as ToasterProps["theme"]}
      position="bottom-center"
      duration={4500}
      gap={8}
      offset={24}
      mobileOffset={16}
      visibleToasts={3}
      className="toaster group"
      icons={{
        success: <CheckCircle2 className="size-4 shrink-0" />,
        error: <CircleAlert className="size-4 shrink-0" />,
        warning: <TriangleAlert className="size-4 shrink-0" />,
        info: <Info className="size-4 shrink-0" />,
        loading: <Loader2 className="size-4 shrink-0 animate-spin" />,
      }}
      toastOptions={{
        classNames: {
          toast: "docklift-toast group-[.toaster]:pointer-events-auto",
        },
      }}
      {...props}
    />
  );
};

export { Toaster };
