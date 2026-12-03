// Chapter picker shared by the local player and the Music Assistant speaker
// bar. The caller owns the position and decides what a seek or toggle does.

use std::rc::Rc;

use crate::components::i18n::use_translation;
use crate::components::modal::Modal;
use yew::prelude::*;

use crate::components::gen_funcs::format_time_rm_hour;
use crate::requests::pod_req::Chapter;
use crate::requests::podcasting2::{chapter_bounds, chapter_progress, http_link, toc_chapters};

#[derive(Properties, PartialEq)]
pub(crate) struct ChapterListProps {
    pub(crate) chapters: Rc<Vec<Chapter>>,
    pub(crate) position: f64,
    pub(crate) duration: f64,
    pub(crate) playing: bool,
    /// Chapter art goes through this server's image proxy when it is set.
    pub(crate) server_name: Option<String>,
    /// Seek to a chapter start, in seconds.
    pub(crate) on_seek: Callback<f64>,
    /// Tapping the current chapter plays or pauses instead.
    pub(crate) on_toggle: Callback<()>,
    pub(crate) on_close: Callback<()>,
}

#[function_component(ChapterList)]
pub(crate) fn chapter_list(props: &ChapterListProps) -> Html {
    let (i18n, _) = use_translation();
    let chapters = toc_chapters(&props.chapters);
    let bounds = chapter_bounds(&chapters, props.duration);

    html! {
        <Modal
            title={AttrValue::from(i18n.t("audio.chapters").to_string())}
            icon={Some(AttrValue::Static("ph-list-numbers"))}
            on_close={props.on_close.clone()}
        >
            <div class="pm-chapters">
                        if chapters.is_empty() {
                            <div class="pm-list-empty">{ i18n.t("audio.no_chapters_available") }</div>
                        }
                        { for chapters.iter().zip(bounds).map(|(chapter, (start, end))| {
                            let is_current = props.position >= start && props.position < end;
                            let progress = chapter_progress(props.position, start, end);
                            let activate = {
                                let on_seek = props.on_seek.clone();
                                let on_toggle = props.on_toggle.clone();
                                Callback::from(move |e: MouseEvent| {
                                    e.stop_propagation();
                                    if is_current {
                                        on_toggle.emit(());
                                    } else {
                                        on_seek.emit(start);
                                    }
                                })
                            };
                            let thumb = chapter.img.as_deref().and_then(http_link).map(|img| {
                                props.server_name.as_deref().map(|server| {
                                    format!("{}/api/proxy/image?url={}", server, urlencoding::encode(img))
                                }).unwrap_or_else(|| img.to_string())
                            });
                            html! {
                                <div
                                    class={classes!("chapter-item", is_current.then_some("current-chapter"))}
                                    onclick={activate.clone()}
                                >
                                    <button class="chapter-play-button" onclick={activate}>
                                        if is_current && props.playing {
                                            <i class="ph ph-pause text-xl"></i>
                                        } else {
                                            <i class="ph ph-play text-xl"></i>
                                        }
                                    </button>
                                    <div class="chapter-info">
                                        if let Some(src) = thumb {
                                            <img src={src} class="ep-chapter-thumb" alt="" />
                                        }
                                        <span class="chapter-title">{ &chapter.title }</span>
                                        if let Some(href) = chapter.url.as_deref().and_then(http_link) {
                                            <a class="ep-chapter-link" href={href.to_string()} target="_blank" rel="noopener noreferrer"
                                                title={i18n.t("podcasting2.chapter_link").to_string()}
                                                onclick={Callback::from(|e: MouseEvent| e.stop_propagation())}>
                                                <i class="ph ph-arrow-square-out"></i>
                                            </a>
                                        }
                                        <span class="chapter-time">{ format_time_rm_hour(start as i32) }</span>
                                        <div class="chapter-progress-container">
                                            <div class="chapter-progress-bar" style={format!("width: {}%", progress)} />
                                        </div>
                                    </div>
                                </div>
                            }
                        }) }
            </div>
        </Modal>
    }
}
