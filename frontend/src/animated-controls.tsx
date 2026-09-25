import { useLayoutEffect, useRef, useState } from 'react';
import { Icon, type icons } from './icons';

export function DragRing({ active }: { active: boolean }) {
  const ring = useRef<SVGCircleElement>(null);
  useLayoutEffect(() => {
    const element = ring.current;
    if (!element) return;
    const current = getComputedStyle(element);
    const target = { opacity: active ? '1' : '0', transform: active ? 'scale(1)' : 'scale(.9)' };
    const animation = element.animate([
      { opacity: current.opacity, transform: current.transform }, target,
    ], { duration: matchMedia('(prefers-reduced-motion: reduce)').matches ? 0 : 200, easing: 'ease', fill: 'forwards' });
    return () => {
      const presented = getComputedStyle(element);
      element.style.opacity = presented.opacity;
      element.style.transform = presented.transform;
      animation.cancel();
    };
  }, [active]);
  return <circle ref={ring} className="point-drag-ring" r="8" />;
}

export function AnimatedIcon({ name }: { name: keyof typeof icons }) {
  const [content, setContent] = useState({ name, previous: null as keyof typeof icons | null, revision: 0 });
  if (content.name !== name) {
    setContent({ name, previous: content.name, revision: content.revision + 1 });
  }
  return <span className="animated-text animated-icon" aria-hidden="true">
    {content.previous && <span key={`out-${content.revision}`} className="animated-text-out"
      onAnimationEnd={() => setContent(current => current.revision === content.revision ? { ...current, previous: null } : current)}><Icon name={content.previous} /></span>}
    <span key={`in-${content.revision}`} className={content.revision ? 'animated-text-in' : undefined}><Icon name={content.name} /></span>
  </span>;
}

export function AnimatedText({ text, tone = '', className, icon, concealed = false }: { text: string; tone?: string; className: string; icon?: keyof typeof icons; concealed?: boolean }) {
  const sourceText = text;
  text = concealed ? '' : text;
  const [content, setContent] = useState({ text, sourceText, tone, icon, concealed, themeTransition: false, previous: null as { text: string; tone: string; icon?: keyof typeof icons } | null, revision: 0 });
  if (content.text !== text || content.tone !== tone || content.icon !== icon || content.concealed !== concealed) {
    setContent({ text, sourceText: concealed && content.concealed ? content.sourceText : sourceText, tone, icon, concealed, themeTransition: content.concealed !== concealed && (concealed || content.sourceText === sourceText), previous: content.text ? { text: content.text, tone: content.tone, icon: content.icon } : null, revision: content.revision + 1 });
  }
  return <span className={`${className} animated-text${content.themeTransition ? ' theme-transition' : ''}`} title={text}>
    {content.previous && <span key={`out-${content.revision}`} className={`animated-text-out ${content.previous.tone}`} aria-hidden="true"
      onAnimationEnd={() => setContent(current => current.revision === content.revision ? { ...current, previous: null } : current)}>{content.previous.icon && <Icon name={content.previous.icon} />}<span>{content.previous.text}</span></span>}
    <span key={`in-${content.revision}`} className={`${content.revision ? 'animated-text-in' : ''} ${content.tone}`} role="status" aria-atomic="true">{content.icon && <Icon name={content.icon} />}<span>{content.text}</span></span>
  </span>;
}

